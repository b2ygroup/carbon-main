// Banco falso em memória que imita o que o Firestore exige — inclusive as
// regras que costumam quebrar em produção: valor undefined, array dentro de
// array e leitura depois de escrita dentro de transação.

"use strict";

const SV = {ts: "__serverTimestamp__", inc: "__increment__", del: "__delete__"};

function makeFieldValue(nowFn) {
  return {
    serverTimestamp: () => ({__sv: SV.ts}),
    increment: (n) => ({__sv: SV.inc, n}),
    delete: () => ({__sv: SV.del}),
    _now: nowFn,
  };
}

function isSentinel(v) {
  return v && typeof v === "object" && v.__sv;
}

// FieldPath.documentId() falso: filtros e ordenação pelo ID do documento.
const DOC_ID = {__docId: true};

function isTimestampLike(v) {
  return v && typeof v === "object" && !(v instanceof Date) && typeof v.toMillis === "function";
}

function comparable(v) {
  if (v instanceof Date) return v.getTime();
  if (v && typeof v.toMillis === "function") return v.toMillis();
  return v;
}

function validate(value, path = "") {
  if (value === undefined) throw new Error(`Firestore: valor undefined em "${path}"`);
  if (Array.isArray(value)) {
    value.forEach((v, i) => {
      if (Array.isArray(v)) throw new Error(`Firestore: array dentro de array em "${path}[${i}]"`);
      validate(v, `${path}[${i}]`);
    });
  } else if (value && typeof value === "object" && !(value instanceof Date) && !isSentinel(value) && !isTimestampLike(value)) {
    for (const [k, v] of Object.entries(value)) validate(v, path ? `${path}.${k}` : k);
  }
}

class FakeDB {
  constructor({now = () => Date.now(), makeTimestamp = null} = {}) {
    this.docs = new Map(); // path -> data
    this.now = now;
    this.makeTimestamp = makeTimestamp || ((ms) => new Date(ms));
    this.failRangeQueries = false;
    this.queryLog = [];
    this.autoId = 0;
    this.FieldValue = makeFieldValue(now);
  }

  collection(path) {
    return new CollectionRef(this, path);
  }

  seed(path, data) {
    this.docs.set(path, structuredCloneDeep(data));
    return this;
  }

  read(path) {
    return this.docs.has(path) ? structuredCloneDeep(this.docs.get(path)) : undefined;
  }

  applyValue(existing, key, value) {
    if (isSentinel(value)) {
      if (value.__sv === SV.ts) return this.makeTimestamp(this.now());
      if (value.__sv === SV.inc) return (typeof existing === "number" ? existing : 0) + value.n;
      if (value.__sv === SV.del) return undefined;
    }
    return value;
  }

  write(path, patch, {merge = false, update = false} = {}) {
    validate(patch);
    const existing = this.docs.get(path);
    if (update && !existing) throw Object.assign(new Error(`NOT_FOUND: ${path}`), {code: 5});
    const base = (merge || update) && existing ? {...existing} : {};
    for (const [k, v] of Object.entries(patch)) {
      const nv = this.applyValue(base[k], k, v);
      if (nv === undefined) delete base[k];
      else base[k] = nv;
    }
    this.docs.set(path, base);
  }

  // Transações em fila: o Firestore real reexecuta a que perde a disputa, então
  // o resultado observável é o mesmo de rodá-las uma depois da outra.
  runTransaction(fn) {
    const run = () => this._runTransaction(fn);
    const p = (this._txQueue || Promise.resolve()).then(run, run);
    this._txQueue = p.catch(() => {});
    return p;
  }

  async _runTransaction(fn) {
    const writes = [];
    let wrote = false;
    const tx = {
      get: async (ref) => {
        if (wrote) throw new Error("Firestore: leituras devem vir antes das escritas na transação");
        if (ref instanceof DocRef) return ref.get();
        return ref.get();
      },
      set: (ref, data, opts) => {
        wrote = true;
        validate(data);
        writes.push(() => this.write(ref.path, data, opts || {}));
      },
      update: (ref, data) => {
        wrote = true;
        validate(data);
        writes.push(() => this.write(ref.path, data, {update: true}));
      },
      delete: (ref) => {
        wrote = true;
        writes.push(() => this.docs.delete(ref.path));
      },
    };
    const result = await fn(tx);
    writes.forEach((w) => w());
    return result;
  }
}

function structuredCloneDeep(v) {
  if (v instanceof Date) return new Date(v.getTime());
  if (isTimestampLike(v)) return v;
  if (Array.isArray(v)) return v.map(structuredCloneDeep);
  if (v && typeof v === "object") {
    const o = {};
    for (const [k, x] of Object.entries(v)) o[k] = structuredCloneDeep(x);
    return o;
  }
  return v;
}

class DocRef {
  constructor(db, path) {
    this.db = db;
    this.path = path;
    this.id = path.split("/").pop();
  }
  collection(name) {
    return new CollectionRef(this.db, `${this.path}/${name}`);
  }
  async get() {
    const data = this.db.read(this.path);
    return {exists: data !== undefined, id: this.id, ref: this, data: () => (data === undefined ? undefined : structuredCloneDeep(data))};
  }
  async set(data, opts) {
    this.db.write(this.path, data, opts || {});
  }
  async update(patch) {
    this.db.write(this.path, patch, {update: true});
  }
  async delete() {
    this.db.docs.delete(this.path);
  }
}

class Query {
  constructor(db, path, filters = [], order = null, lim = null) {
    this.db = db;
    this.path = path;
    this.filters = filters;
    this.order = order;
    this.lim = lim;
  }
  where(field, op, val) {
    return new Query(this.db, this.path, [...this.filters, {field, op, val}], this.order, this.lim);
  }
  orderBy(field, dir = "asc") {
    return new Query(this.db, this.path, this.filters, {field, dir}, this.lim);
  }
  limit(n) {
    return new Query(this.db, this.path, this.filters, this.order, n);
  }
  async get() {
    const hasRange = this.filters.some((f) => [">", ">=", "<", "<="].includes(f.op));
    this.db.queryLog.push({path: this.path, filters: this.filters, order: this.order});
    if (hasRange && this.db.failRangeQueries) {
      throw Object.assign(new Error("9 FAILED_PRECONDITION: The query requires an index."), {code: 9});
    }
    const prefix = `${this.path}/`;
    let rows = [];
    for (const [p, data] of this.db.docs) {
      if (!p.startsWith(prefix) || p.slice(prefix.length).includes("/")) continue;
      rows.push({path: p, data});
    }
    rows = rows.filter(({path, data}) => this.filters.every((f) => {
      const a = f.field === DOC_ID ? path.split("/").pop() : comparable(data[f.field]);
      const b = comparable(f.val);
      if (a === undefined) return false;
      switch (f.op) {
        case "==": return a === b;
        case ">=": return a >= b;
        case ">": return a > b;
        case "<=": return a <= b;
        case "<": return a < b;
        case "in": return f.val.map(comparable).includes(a);
        default: throw new Error(`op não suportado: ${f.op}`);
      }
    }));
    if (this.order) {
      const {field, dir} = this.order;
      rows.sort((x, y) => {
        const a = field === DOC_ID ? x.path.split("/").pop() : comparable(x.data[field]);
        const b = field === DOC_ID ? y.path.split("/").pop() : comparable(y.data[field]);
        return (a < b ? -1 : a > b ? 1 : 0) * (dir === "desc" ? -1 : 1);
      });
    }
    if (this.lim) rows = rows.slice(0, this.lim);
    const docs = rows.map(({path, data}) => ({
      exists: true, id: path.split("/").pop(), ref: new DocRef(this.db, path), data: () => structuredCloneDeep(data),
    }));
    return {docs, empty: docs.length === 0, size: docs.length};
  }
}

class CollectionRef extends Query {
  constructor(db, path) {
    super(db, path);
  }
  doc(id) {
    const realId = id || `auto${++this.db.autoId}`;
    return new DocRef(this.db, `${this.path}/${realId}`);
  }
  async add(data) {
    const ref = this.doc();
    await ref.set(data);
    return ref;
  }
}

module.exports = {FakeDB, DOC_ID};
