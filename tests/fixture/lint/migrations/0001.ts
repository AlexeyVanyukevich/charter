interface Kysely<T> {
  schema: T
}

export function up(db: Kysely<any>): unknown {
  return db.schema
}
