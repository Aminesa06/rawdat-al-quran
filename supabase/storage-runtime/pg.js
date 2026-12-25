"use strict";
var __defProp = Object.defineProperty;
var __getOwnPropDesc = Object.getOwnPropertyDescriptor;
var __getOwnPropNames = Object.getOwnPropertyNames;
var __hasOwnProp = Object.prototype.hasOwnProperty;
var __export = (target, all) => {
  for (var name in all)
    __defProp(target, name, { get: all[name], enumerable: true });
};
var __copyProps = (to, from, except, desc) => {
  if (from && typeof from === "object" || typeof from === "function") {
    for (let key of __getOwnPropNames(from))
      if (!__hasOwnProp.call(to, key) && key !== except)
        __defProp(to, key, { get: () => from[key], enumerable: !(desc = __getOwnPropDesc(from, key)) || desc.enumerable });
  }
  return to;
};
var __toCommonJS = (mod) => __copyProps(__defProp({}, "__esModule", { value: true }), mod);
var pg_exports = {};
__export(pg_exports, {
  S3_KEYS_SCRATCH_TABLE_QUALIFIED_PATTERN: () => S3_KEYS_SCRATCH_TABLE_QUALIFIED_PATTERN,
  StoragePgDB: () => StoragePgDB,
  escapeLike: () => escapeLike
});
module.exports = __toCommonJS(pg_exports);
var import_node_crypto = require("node:crypto");
var import_database = require("../../internal/database/index.js");
var import_migrations = require("../../internal/database/migrations/index.js");
var import_errors = require("../../internal/errors/index.js");
var import_hashing = require("../../internal/hashing/index.js");
var import_monitoring = require("../../internal/monitoring/index.js");
var import_metrics = require("../../internal/monitoring/metrics.js");
var import_lifecycle = require("../lifecycle/index.js");
var import_counters = require("../lifecycle/counters.js");
var import_pg = require("pg");
var import_config = require("../../config.js");
var import_limits = require("../limits.js");
var import_schemas = require("../schemas/index.js");
var import_columns = require("./columns.js");
var import_errors2 = require("./errors.js");
var import_lifecycle2 = require("./lifecycle.js");
const STORAGE_SAVEPOINT_PREFIX = "storage_pg_query";
const { databaseEngine, databaseStatementTimeout, isMultitenant, databaseHealthcheckUnscoped } = (0, import_config.getConfig)();
const S3_KEYS_SCRATCH_TABLE_SCHEMA = "storage";
const S3_KEYS_SCRATCH_TABLE_PREFIX = "_s3_remote_keys_";
const S3_KEYS_SCRATCH_TABLE_MAX_AGE_MS = 24 * 60 * 60 * 1e3;
const S3_KEYS_SCRATCH_TABLE_PATTERN = `^${S3_KEYS_SCRATCH_TABLE_PREFIX}([0-9]{13})(?:_[A-Za-z0-9_]+)?$`;
const S3_KEYS_SCRATCH_TABLE_QUALIFIED_PATTERN = `^${S3_KEYS_SCRATCH_TABLE_SCHEMA}\\.${S3_KEYS_SCRATCH_TABLE_PATTERN.slice(1)}`;
const S3_KEYS_SCRATCH_TABLE_QUALIFIED_REGEX = new RegExp(S3_KEYS_SCRATCH_TABLE_QUALIFIED_PATTERN);
const SEARCH_OBJECTS_MAX_LIMIT = 1500;
function quoteS3KeysScratchTable(tableName) {
  if (!S3_KEYS_SCRATCH_TABLE_QUALIFIED_REGEX.test(tableName)) {
    throw import_errors.ERRORS.InvalidParameter("tmpTable");
  }
  return (0, import_database.quoteQualifiedIdentifier)(tableName);
}
function escapeLike(str) {
  return str.replace(/\\/g, "\\\\").replace(/([%_])/g, "\\$1");
}
function buildVersioningConditions(noncurrentVersions, deleteMarkers) {
  const conditions = [];
  if (noncurrentVersions === "exclude") {
    conditions.push("archived_at IS NULL");
  } else if (noncurrentVersions === "only") {
    conditions.push("archived_at IS NOT NULL");
  }
  if (deleteMarkers === "exclude") {
    conditions.push("NOT is_delete_marker");
  } else if (deleteMarkers === "only") {
    conditions.push("is_delete_marker");
  }
  return conditions;
}
const HEALTHCHECK_SQL = "SELECT id from storage.buckets limit 1";
const HEALTHCHECK_QUERY_OPTIONS = Object.freeze({
  timeoutMs: databaseStatementTimeout
});
function recordDbQueryDuration(queryName, startTime) {
  import_metrics.dbQueryPerformance.record((performance.now() - startTime) / 1e3, { name: queryName });
}
const LIFECYCLE_LOCK_TIMEOUT_MS = 5e3;
const LIFECYCLE_BUCKET_MATCH = `bucket.type = 'STANDARD'`;
const LIFECYCLE_CLAIM_IDENTITY = `state.bucket_id = $1 AND state.claim_id = $2::uuid`;
const LIFECYCLE_BUCKET_COLUMNS = [
  "id",
  "name",
  "type",
  "versioning_status",
  "lifecycle_configuration",
  "lifecycle_configuration_generation"
].join(",");
async function executeQuery(db, statement, signal) {
  try {
    return await db.query(statement, { signal });
  } catch (error) {
    throw mapPgError(error, typeof statement === "string" ? statement : statement.text);
  }
}
function healthcheckProbe(db, signal) {
  return executeQuery(db, HEALTHCHECK_SQL, signal);
}
class TestPermissionRollbackError extends Error {
  constructor() {
    super("Rollback test permission transaction");
    this.name = "TestPermissionRollbackError";
    Object.setPrototypeOf(this, TestPermissionRollbackError.prototype);
  }
}
const testPermissionRollbackError = new TestPermissionRollbackError();
testPermissionRollbackError.stack = void 0;
Object.freeze(testPermissionRollbackError);
class StoragePgDB {
  constructor(connection, options) {
    this.connection = connection;
    this.options = options;
    this.tenantHost = options.host;
    this.tenantId = options.tenantId;
    this.reqId = options.reqId;
    this.sbReqId = options.sbReqId;
    this.role = connection.role;
    this.latestMigration = options.latestMigration;
    const migrationOrdinal = this.latestMigration ? import_migrations.DBMigration[this.latestMigration] : void 0;
    this.supportsCustomMetadataColumns = !this.latestMigration || migrationOrdinal !== void 0 && migrationOrdinal >= import_migrations.DBMigration["custom-metadata"];
    this.supportsMultipartMetadataColumn = !this.latestMigration || migrationOrdinal !== void 0 && migrationOrdinal >= import_migrations.DBMigration["s3-multipart-uploads-metadata"];
    this.objectColumnPolicy = migrationOrdinal === void 0 ? this.latestMigration ? import_columns.SelectColumnPolicy.objectWithoutUserMetadataOrVersioning : void 0 : this.objectColumnPolicyForMigrations(
      migrationOrdinal >= import_migrations.DBMigration["custom-metadata"],
      migrationOrdinal >= import_migrations.DBMigration["object-versioning-core"]
    );
    this.bucketColumnPolicy = migrationOrdinal === void 0 ? void 0 : migrationOrdinal < import_migrations.DBMigration["iceberg-catalog-flag-on-buckets"] ? import_columns.SelectColumnPolicy.bucketWithoutTypeOrVersioningStatus : migrationOrdinal < import_migrations.DBMigration["object-versioning-core"] ? import_columns.SelectColumnPolicy.bucketWithoutVersioningStatus : import_columns.SelectColumnPolicy.none;
    if (this.supportsCustomMetadataColumns) {
      this.multipartColumnPolicy = this.supportsMultipartMetadataColumn ? import_columns.SelectColumnPolicy.none : import_columns.SelectColumnPolicy.multipartWithoutMetadata;
    } else {
      this.multipartColumnPolicy = this.supportsMultipartMetadataColumn ? import_columns.SelectColumnPolicy.multipartWithoutUserMetadata : import_columns.SelectColumnPolicy.multipartWithoutUserOrMultipartMetadata;
    }
  }
  connection;
  options;
  tenantHost;
  tenantId;
  reqId;
  sbReqId;
  role;
  latestMigration;
  objectColumnPolicy;
  multipartColumnPolicy;
  bucketColumnPolicy;
  supportsCustomMetadataColumns;
  supportsMultipartMetadataColumn;
  async withTransaction(fn, opts) {
    const parentTnx = this.options.tnx;
    const tnx = parentTnx ?? await this.connection.transaction(opts);
    const savepoint = parentTnx ? (0, import_database.nextSavepointName)(tnx, STORAGE_SAVEPOINT_PREFIX) : void 0;
    const scope = parentTnx ? this.options.scope ?? {} : {};
    const scopeAtEntry = parentTnx ? scope.applied : void 0;
    let savepointEstablished = false;
    let scopeToRestore;
    try {
      if (savepoint) {
        await createSavepoint(tnx, savepoint);
        savepointEstablished = true;
      }
      if (!parentTnx || !scopeAtEntry || scopeAtEntry.role !== this.connection.role) {
        scopeToRestore = parentTnx ? this.scopeToRestoreAfterSwitch(scope) : void 0;
        await this.applyScope(tnx, scope);
      }
      const storageWithTnx = new StoragePgDB(this.connection, {
        ...this.options,
        tnx,
        scope
      });
      const result = await fn(storageWithTnx);
      if (savepoint) {
        if (scopeToRestore) {
          await this.applyScope(tnx, scope, scopeToRestore);
        }
        await tnx.query(`RELEASE SAVEPOINT ${savepoint}`);
      } else {
        await tnx.commit();
      }
      return result;
    } catch (e) {
      if (savepointEstablished && savepoint && !tnx.isCompleted()) {
        try {
          await rollbackSavepoint(tnx, savepoint);
          scope.applied = scopeAtEntry;
        } catch (rollbackError) {
          scope.applied = void 0;
          import_monitoring.logSchema.warning(import_monitoring.logger, "[StoragePgDB] Failed to rollback savepoint", {
            type: "db",
            tenantId: this.tenantId,
            project: this.tenantId,
            reqId: this.reqId,
            sbReqId: this.sbReqId,
            error: rollbackError,
            metadata: JSON.stringify({ originalError: String(e), savepoint })
          });
        }
      } else if (!savepoint) {
        try {
          await tnx.rollback();
        } catch (rollbackError) {
          import_monitoring.logSchema.warning(import_monitoring.logger, "[StoragePgDB] Failed to rollback transaction", {
            type: "db",
            tenantId: this.tenantId,
            project: this.tenantId,
            reqId: this.reqId,
            sbReqId: this.sbReqId,
            error: rollbackError,
            metadata: JSON.stringify({ originalError: String(e) })
          });
        }
      }
      throw mapPgError(e);
    }
  }
  tenant() {
    return {
      ref: this.tenantId,
      host: this.tenantHost
    };
  }
  objectColumnPolicyForMigrations(hasCustomMetadata, hasVersioning) {
    if (hasCustomMetadata) {
      return hasVersioning ? import_columns.SelectColumnPolicy.none : import_columns.SelectColumnPolicy.objectWithoutVersioning;
    }
    return hasVersioning ? import_columns.SelectColumnPolicy.objectWithoutUserMetadata : import_columns.SelectColumnPolicy.objectWithoutUserMetadataOrVersioning;
  }
  async getObjectColumnPolicy() {
    if (this.objectColumnPolicy !== void 0) {
      return this.objectColumnPolicy;
    }
    const [hasCustomMetadata, hasVersioning] = await Promise.all([
      this.hasMigration("custom-metadata"),
      this.hasMigration("object-versioning-core")
    ]);
    return this.objectColumnPolicyForMigrations(hasCustomMetadata, hasVersioning);
  }
  async hasMigration(migration) {
    const reportedOrdinal = this.latestMigration ? import_migrations.DBMigration[this.latestMigration] : void 0;
    if (reportedOrdinal !== void 0) {
      return reportedOrdinal >= import_migrations.DBMigration[migration];
    }
    return (0, import_migrations.tenantHasMigrations)(this.tenantId, migration);
  }
  async applyScope(tnx, scope, connection = this.connection) {
    await connection.setScope(tnx);
    scope.applied = connection;
  }
  hasDifferentScopeThanParent() {
    return Boolean(
      this.options.parentConnection?.role && this.connection.role !== this.options.parentConnection.role
    );
  }
  /**
   * Whether a query on this database must switch the transaction scope first.
   * When the applied scope is unknown (transaction created outside StoragePgDB),
   * fall back to comparing roles with the parent connection, which is what an
   * external caller would have scoped it to.
   */
  scopeSwitchNeeded(scope) {
    const applied = scope?.applied;
    return applied ? applied.role !== this.connection.role : this.hasDifferentScopeThanParent();
  }
  scopeToRestoreAfterSwitch(scope) {
    return scope?.applied ?? (this.hasDifferentScopeThanParent() ? this.options.parentConnection : void 0);
  }
  asCaller() {
    const callerConnection = this.options.callerConnection ?? this.connection;
    return new StoragePgDB(callerConnection, {
      ...this.options,
      callerConnection,
      parentConnection: this.connection,
      parentTnx: this.options.tnx
    });
  }
  asSuperUser() {
    return new StoragePgDB(this.connection.asSuperUser(), {
      ...this.options,
      callerConnection: this.options.callerConnection ?? this.connection,
      tnx: this.options.tnx,
      parentConnection: this.options.parentConnection ?? this.connection,
      parentTnx: this.options.tnx
    });
  }
  asUser(user) {
    if (this.options.tnx) {
      throw import_errors.ERRORS.InternalError(void 0, "asUser cannot be called inside an active transaction");
    }
    const userConnection = this.connection.asUser(user);
    return new StoragePgDB(userConnection, {
      ...this.options,
      callerConnection: userConnection,
      parentConnection: void 0,
      parentTnx: void 0
    });
  }
  get isPermissionProbe() {
    return this.options.isPermissionProbe === true;
  }
  async deleteReturningColumns(mayPromote) {
    if (!this.isPermissionProbe) {
      return "*";
    }
    return mayPromote && await this.hasMigration("object-versioning-core") ? "name, version, archived_at" : "name, version";
  }
  async testPermission(fn) {
    let result;
    try {
      await this.withTransaction(async (db) => {
        const probeDb = db.isPermissionProbe ? db : new StoragePgDB(db.connection, { ...db.options, isPermissionProbe: true });
        result = await fn(probeDb);
        throw testPermissionRollbackError;
      });
    } catch (e) {
      if (e === testPermissionRollbackError) {
        return result;
      }
      throw e;
    }
    return result;
  }
  async authorizeReportDeleteCandidates(bucketId, objectNames, objectVersions) {
    return this.runQuery("AuthorizeReportDeleteCandidates", async (db, signal) => {
      const result = await this.query(
        db,
        {
          text: `
            SELECT object_name, object_version
            FROM public.authorize_report_delete_candidates($1, $2::text[], $3::text[])
          `,
          values: [bucketId, objectNames, objectVersions]
        },
        signal
      );
      return result.rows;
    });
  }
  deleteAnalyticsBucket(id, opts) {
    return this.runQuery("DeleteAnalyticsBucket", async (db, signal) => {
      const result = opts?.soft ? await this.query(
        db,
        {
          text: `
                UPDATE storage.buckets_analytics
                SET deleted_at = now()
                WHERE id = $1
                  AND deleted_at IS NULL
                RETURNING *
              `,
          values: [id]
        },
        signal
      ) : await this.query(
        db,
        {
          text: `
                DELETE FROM storage.buckets_analytics
                WHERE id = $1
                RETURNING *
              `,
          values: [id]
        },
        signal
      );
      const deleted = result.rows[0];
      if (!deleted) {
        throw import_errors.ERRORS.NoSuchBucket(id);
      }
      return deleted;
    });
  }
  listAnalyticsBuckets(columns, options) {
    const selectedColumns = (0, import_columns.selectColumns)(columns);
    return this.runQuery("ListIcebergBuckets", async (db, signal) => {
      const values = [];
      const conditions = ["deleted_at IS NULL"];
      if (options?.search !== void 0 && options.search.length > 0) {
        values.push(`%${escapeLike(options.search)}%`);
        conditions.push(`name LIKE $${values.length}`);
      }
      const orderBy = options?.sortColumn ? `${(0, import_database.quoteIdentifier)(options.sortColumn)} ${normalizeSortOrder(options.sortOrder)}` : `"name" ASC`;
      let pagination = "";
      if (options?.limit !== void 0) {
        values.push(options.limit);
        pagination += ` LIMIT $${values.length}`;
      }
      if (options?.offset !== void 0) {
        values.push(options.offset);
        pagination += ` OFFSET $${values.length}`;
      }
      const result = await this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.buckets_analytics
            WHERE ${conditions.join(" AND ")}
            ORDER BY ${orderBy}
            ${pagination}
          `,
          values
        },
        signal
      );
      return result.rows;
    });
  }
  findAnalyticsBucketByName(name) {
    return this.runQuery("FindAnalyticsBucketByName", async (db, signal) => {
      const result = await this.query(
        db,
        {
          text: `
            SELECT *
            FROM storage.buckets_analytics
            WHERE name = $1
              AND deleted_at IS NULL
            LIMIT 1
          `,
          values: [name]
        },
        signal
      );
      const bucket = result.rows[0];
      if (!bucket) {
        throw import_errors.ERRORS.NoSuchBucket(name);
      }
      return bucket;
    });
  }
  createAnalyticsBucket(data) {
    return this.runQuery("CreateAnalyticsBucket", async (db, signal) => {
      const result = await this.query(
        db,
        {
          text: `
            INSERT INTO storage.buckets_analytics (name)
            VALUES ($1)
            ON CONFLICT (name) WHERE deleted_at IS NULL DO NOTHING
            RETURNING *
          `,
          values: [data.name]
        },
        signal
      );
      const bucket = result.rows[0];
      if (!bucket) {
        throw import_errors.ERRORS.ResourceAlreadyExists();
      }
      return bucket;
    });
  }
  async createBucket(data) {
    const bucketData = {
      id: data.id,
      name: data.name,
      owner: (0, import_limits.isUuid)(data.owner || "") ? data.owner : void 0,
      owner_id: data.owner,
      public: data.public,
      allowed_mime_types: data.allowed_mime_types,
      file_size_limit: data.file_size_limit
    };
    if (await this.hasMigration("iceberg-catalog-flag-on-buckets")) {
      bucketData.type = "STANDARD";
    }
    if (await this.hasMigration("object-versioning-core")) {
      if (data.versioning_status === "SUSPENDED") {
        throw import_errors.ERRORS.InvalidParameter("versioning_status", {
          message: "Cannot suspend versioning on a bucket that has never had it enabled"
        });
      }
      bucketData.versioning_status = data.versioning_status ?? "DISABLED";
    }
    try {
      const result = await this.runQuery("CreateBucket", async (db, signal) => {
        const insert = buildInsert(bucketData);
        return this.query(
          db,
          {
            text: `
              INSERT INTO storage.buckets (${insert.columns})
              VALUES (${insert.placeholders})
            `,
            values: insert.values
          },
          signal
        );
      });
      if (!result.rowCount) {
        throw import_errors.ERRORS.NoSuchBucket(data.id);
      }
      return bucketData;
    } catch (e) {
      if ((0, import_errors.isStorageError)(import_errors.ErrorCode.ResourceAlreadyExists, e)) {
        throw import_errors.ERRORS.BucketAlreadyExists(data.id, e);
      }
      throw e;
    }
  }
  async getBucketColumnPolicy() {
    if (this.bucketColumnPolicy !== void 0) {
      return this.bucketColumnPolicy;
    }
    const hasBucketType = await this.hasMigration("iceberg-catalog-flag-on-buckets");
    const hasVersioningStatus = await this.hasMigration("object-versioning-core");
    return !hasBucketType ? import_columns.SelectColumnPolicy.bucketWithoutTypeOrVersioningStatus : !hasVersioningStatus ? import_columns.SelectColumnPolicy.bucketWithoutVersioningStatus : import_columns.SelectColumnPolicy.none;
  }
  async findBucketById(bucketId, columns = "id", filters) {
    const selectedColumns = (0, import_columns.selectColumns)(columns, await this.getBucketColumnPolicy());
    const result = await this.runQuery("FindBucketById", async (db, signal) => {
      const conditions = ["id = $1"];
      const values = [bucketId];
      if (typeof filters?.isPublic !== "undefined") {
        values.push(filters.isPublic);
        conditions.push(`public = $${values.length}`);
      }
      const result2 = await this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.buckets
            WHERE ${conditions.join(" AND ")}
            LIMIT 1
            ${lockClause(filters)}
          `,
          values
        },
        signal
      );
      return result2.rows[0];
    });
    if (!result && !filters?.dontErrorOnEmpty) {
      throw import_errors.ERRORS.NoSuchBucket(bucketId);
    }
    return result;
  }
  /**
   * Finds several buckets in one statement, returned in ascending id order.
   * A locking read (forShare/forUpdate) therefore locks the rows in that same
   * order, so callers locking overlapping bucket sets cannot deadlock each other.
   */
  async findBucketsById(bucketIds, columns = "id", filters) {
    const uniqueIds = [...new Set(bucketIds)];
    if (uniqueIds.length === 0) {
      return [];
    }
    const selectedColumns = (0, import_columns.selectColumns)(columns, await this.getBucketColumnPolicy());
    const buckets = await this.runQuery("FindBucketsById", async (db, signal) => {
      const conditions = ["id = ANY($1::text[])"];
      const values = [uniqueIds];
      if (typeof filters?.isPublic !== "undefined") {
        values.push(filters.isPublic);
        conditions.push(`public = $${values.length}`);
      }
      const result = await this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.buckets
            WHERE ${conditions.join(" AND ")}
            ORDER BY id
            ${lockClause(filters)}
          `,
          values
        },
        signal
      );
      return result.rows;
    });
    if (!filters?.dontErrorOnEmpty && buckets.length < uniqueIds.length) {
      const found = new Set(buckets.map((bucket) => bucket.id));
      throw import_errors.ERRORS.NoSuchBucket(uniqueIds.find((id) => !found.has(id)) ?? uniqueIds.join(","));
    }
    return buckets;
  }
  async findLifecycleBucket(bucketId) {
    await (0, import_lifecycle.assertLifecycleSchemaReady)(this, bucketId);
    const bucket = await this.findBucketById(bucketId, LIFECYCLE_BUCKET_COLUMNS);
    assertStandardLifecycleBucket(bucket);
    return bucket;
  }
  async putLifecycleConfiguration(bucketId, configuration) {
    return this.mutateLifecycleConfiguration({
      bucketId,
      queryName: "PutLifecycleConfiguration",
      unchanged: (locked) => (0, import_lifecycle.lifecycleConfigurationsEqual)(locked.lifecycle_configuration, configuration),
      write: (unchanged) => ({
        text: `
                  UPDATE storage.buckets
                  SET lifecycle_configuration = $2::jsonb,
                      lifecycle_configuration_generation = $3::uuid
                  WHERE id = $1
                  RETURNING ${(0, import_columns.selectColumns)(LIFECYCLE_BUCKET_COLUMNS)}
                `,
        values: [
          bucketId,
          JSON.stringify(unchanged ? unchanged.lifecycle_configuration : configuration),
          unchanged ? unchanged.lifecycle_configuration_generation : (0, import_node_crypto.randomUUID)()
        ]
      })
    });
  }
  async deleteLifecycleConfiguration(bucketId) {
    return this.mutateLifecycleConfiguration({
      bucketId,
      queryName: "DeleteLifecycleConfiguration",
      unchanged: (locked) => locked.lifecycle_configuration === null,
      write: () => ({
        text: `
                  UPDATE storage.buckets
                  SET lifecycle_configuration = NULL,
                      lifecycle_configuration_generation = NULL
                  WHERE id = $1
                  RETURNING ${(0, import_columns.selectColumns)(LIFECYCLE_BUCKET_COLUMNS)}
                `,
        values: [bucketId]
      })
    });
  }
  async countObjectsInBucket(bucketId, limit) {
    if (limit !== void 0) {
      const result2 = await this.runQuery("CountObjectsInBucketWithLimit", async (db, signal) => {
        return this.query(
          db,
          {
            text: `
              SELECT COUNT(*)::int AS count
              FROM (
                SELECT 1
                FROM storage.objects
                WHERE bucket_id = $1
                LIMIT $2
              ) AS limited
            `,
            values: [bucketId, limit]
          },
          signal
        );
      });
      return result2.rows[0]?.count || 0;
    }
    const result = await this.runQuery("CountObjectsInBucket", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT COUNT(*)::int AS count
            FROM storage.objects
            WHERE bucket_id = $1
          `,
          values: [bucketId]
        },
        signal
      );
    });
    return result.rows[0]?.count || 0;
  }
  async listObjects(bucketId, columns = "id", limit = 10, before, nextToken, nextTokenVersion, filters) {
    const selectedColumns = (0, import_columns.selectColumns)(columns);
    const hasVersioning = filters ? await this.hasMigration("object-versioning-core") : false;
    const result = await this.runQuery("ListObjects", async (db, signal) => {
      const conditions = ["bucket_id = $1"];
      const values = [bucketId];
      if (hasVersioning && filters) {
        conditions.push(
          ...buildVersioningConditions(
            filters.noncurrentVersions ?? "include",
            filters.deleteMarkers ?? "include"
          )
        );
      }
      if (before) {
        values.push(before.toISOString());
        conditions.push(`created_at < $${values.length}`);
      }
      if (nextToken) {
        values.push(nextToken);
        const namePlaceholder = values.length;
        if (nextTokenVersion === null) {
          conditions.push(`name COLLATE "C" > $${namePlaceholder}`);
        } else if (nextTokenVersion !== void 0) {
          values.push(nextTokenVersion);
          conditions.push(`name COLLATE "C" >= $${namePlaceholder}`);
          conditions.push(
            `((name COLLATE "C", version) > ($${namePlaceholder}, $${values.length}) OR (name COLLATE "C" = $${namePlaceholder} AND version IS NULL))`
          );
        } else {
          conditions.push(`name COLLATE "C" > $${namePlaceholder}`);
        }
      }
      values.push(limit);
      return this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.objects
            WHERE ${conditions.join(" AND ")}
            ORDER BY name COLLATE "C", version
            LIMIT $${values.length}
          `,
          values
        },
        signal
      );
    });
    return result.rows;
  }
  async listObjectsV2(bucketId, options) {
    let useNewSearchVersion2 = true;
    let hasSortSupport = false;
    if (options?.delimiter) {
      if (isMultitenant) {
        useNewSearchVersion2 = await this.hasMigration("search-v2");
      }
      if (useNewSearchVersion2 && options.delimiter === "/") {
        hasSortSupport = await this.hasMigration("add-search-v2-sort-support") || await this.hasMigration("search-v2-optimised");
      }
    }
    const hasVersioningStatus = await this.hasMigration("list-objects-with-versions");
    const noncurrentVersions = hasVersioningStatus ? options?.noncurrentVersions ?? "exclude" : "exclude";
    const deleteMarkers = hasVersioningStatus ? options?.deleteMarkers ?? "exclude" : "exclude";
    const multiRow = noncurrentVersions === "only" || noncurrentVersions === "include";
    return this.runQuery("ListObjectsV2", async (db, signal) => {
      if (!options?.delimiter || options?.exactMatch) {
        const values = [bucketId, options?.maxKeys || 100];
        const conditions = ["bucket_id = $1"];
        if (hasVersioningStatus) {
          conditions.push(...buildVersioningConditions(noncurrentVersions, deleteMarkers));
        }
        const allowedSortColumns = /* @__PURE__ */ new Set(["updated_at", "created_at"]);
        const allowedSortOrders = /* @__PURE__ */ new Set(["asc", "desc"]);
        const sortColumn = options?.sortBy?.column && allowedSortColumns.has(options.sortBy.column) ? options.sortBy.column : void 0;
        const sortColumnExpression = sortColumn ? `COALESCE(date_trunc('milliseconds', ${(0, import_database.quoteIdentifier)(sortColumn)}), 'epoch'::timestamptz)` : void 0;
        const sortOrder = options?.sortBy?.order && allowedSortOrders.has(options.sortBy.order) ? options.sortBy.order : "asc";
        const pageOperator = sortOrder === "asc" ? ">" : "<";
        if (options?.exactMatch) {
          values.push(options.nextToken ?? options.prefix ?? "");
          conditions.push(`name COLLATE "C" = $${values.length}`);
        } else if (options?.prefix) {
          values.push(`${escapeLike(options.prefix)}%`);
          conditions.push(`name COLLATE "C" LIKE $${values.length}`);
        }
        if (options?.startAfter && !options?.nextToken) {
          values.push(options.startAfter);
          conditions.push(`name COLLATE "C" ${pageOperator} $${values.length}`);
        }
        if (options?.nextToken) {
          if (sortColumn) {
            values.push(options.sortBy?.after ?? null, options.nextToken);
            const tsPlaceholder = values.length - 1;
            const namePlaceholder = values.length;
            let storedVersionClause = "''";
            let cursorVersionClause = "''";
            if (multiRow) {
              storedVersionClause = "COALESCE(version, '')";
              values.push(options.sortBy?.afterVersion || "");
              cursorVersionClause = `$${values.length}`;
            }
            conditions.push(
              `ROW(${sortColumnExpression}, name COLLATE "C", ${storedVersionClause}) ${pageOperator} ROW(date_trunc('milliseconds', COALESCE(NULLIF($${tsPlaceholder}, '')::timestamptz, 'epoch'::timestamptz)), $${namePlaceholder}, ${cursorVersionClause})`
            );
          } else if (multiRow) {
            values.push(
              options.nextToken,
              options.sortBy?.afterArchivedAt || "",
              options.sortBy?.afterVersion || ""
            );
            const namePlaceholder = values.length - 2;
            const tsPlaceholder = values.length - 1;
            const versionPlaceholder = values.length;
            const archivedAt = "COALESCE(date_trunc('milliseconds', archived_at), 'infinity'::timestamptz)";
            conditions.push(
              `name COLLATE "C" ${pageOperator === ">" ? ">=" : "<="} $${namePlaceholder}`
            );
            conditions.push(
              `(name COLLATE "C" ${pageOperator} $${namePlaceholder} OR (name COLLATE "C" = $${namePlaceholder} AND (NULLIF($${tsPlaceholder}, '') IS NULL OR ${archivedAt} < NULLIF($${tsPlaceholder}, '')::timestamptz OR (${archivedAt} = NULLIF($${tsPlaceholder}, '')::timestamptz AND COALESCE(version, '') > $${versionPlaceholder}))))`
            );
          } else {
            values.push(options.nextToken);
            conditions.push(`name COLLATE "C" ${pageOperator} $${values.length}`);
          }
        }
        const result2 = await this.query(
          db,
          {
            text: `
              SELECT id, name, metadata, updated_at, created_at, last_accessed_at
                ${hasVersioningStatus ? ", version, archived_at, is_delete_marker, is_versioned" : ""}
              FROM storage.objects
              WHERE ${conditions.join(" AND ")}
              ORDER BY ${sortColumnExpression ? `${sortColumnExpression} ${sortOrder}, ` : ""}
                name COLLATE "C" ${sortOrder}${!sortColumn && multiRow ? ", COALESCE(date_trunc('milliseconds', archived_at), 'infinity'::timestamptz) DESC, COALESCE(version, '') ASC" : ""}${sortColumn && multiRow ? `, COALESCE(version, '') ${sortOrder}` : ""}
              LIMIT $2
            `,
            values
          },
          signal
        );
        return result2.rows;
      }
      if (useNewSearchVersion2 && options?.delimiter === "/") {
        const sortParams = [];
        if (hasSortSupport || hasVersioningStatus) {
          sortParams.push(
            options?.sortBy?.order || "asc",
            options?.sortBy?.column || "name",
            options?.sortBy?.after || null
          );
        }
        const versioningParams = [];
        if (hasVersioningStatus) {
          versioningParams.push(
            noncurrentVersions,
            deleteMarkers,
            options?.sortBy?.afterArchivedAt || null,
            options?.sortBy?.afterVersion || "",
            options?.nextToken !== void 0
          );
        }
        const levels = !options?.prefix ? 1 : options.prefix.split("/").length;
        const searchParams = [
          options?.prefix || "",
          bucketId,
          options?.maxKeys || 1e3,
          levels,
          options?.startAfter || "",
          ...sortParams,
          ...versioningParams
        ];
        const paramPlaceholders = searchParams.map((_, index) => `$${index + 1}`).join(",");
        const result2 = await this.query(
          db,
          {
            text: `select * from storage.search_v2(${paramPlaceholders})`,
            values: searchParams
          },
          signal
        );
        return result2.rows;
      }
      const listParamPlaceholders = hasVersioningStatus ? "$1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11" : "$1,$2,$3,$4,$5,$6";
      const listValues = [
        bucketId,
        options?.prefix,
        options?.delimiter,
        options?.maxKeys,
        options?.startAfter || "",
        options?.nextToken || ""
      ];
      if (hasVersioningStatus) {
        listValues.push(
          options?.sortBy?.order || "asc",
          noncurrentVersions,
          deleteMarkers,
          options?.sortBy?.afterArchivedAt || null,
          options?.sortBy?.afterVersion || ""
        );
      }
      const result = await this.query(
        db,
        {
          text: `select * from storage.list_objects_with_delimiter(${listParamPlaceholders})`,
          values: listValues
        },
        signal
      );
      return result.rows;
    });
  }
  async deleteBucket(bucketId) {
    const result = await this.runQuery("DeleteBucket", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            DELETE FROM storage.buckets
            WHERE id = ANY($1::text[])
          `,
          values: [Array.isArray(bucketId) ? bucketId : [bucketId]]
        },
        signal
      );
    });
    return result.rowCount || 0;
  }
  async listBuckets(columns = "id", options) {
    if (options?.startAfter !== void 0 && (options.sortColumn !== "name" || normalizeSortOrder(options.sortOrder) !== "ASC")) {
      throw import_errors.ERRORS.InvalidParameter("startAfter", {
        message: "startAfter requires sorting by name in ascending order"
      });
    }
    const selectedColumns = (0, import_columns.selectColumns)(columns, import_columns.SelectColumnPolicy.syntheticBucket);
    return this.runQuery("ListBuckets", async (db, signal) => {
      const conditions = [];
      const values = [];
      if (options?.search !== void 0 && options.search.length > 0) {
        values.push(`%${escapeLike(options.search)}%`);
        conditions.push(`name ILIKE $${values.length}`);
      }
      if (options?.prefix) {
        values.push(`${escapeLike(options.prefix)}%`);
        conditions.push(`name COLLATE "C" LIKE $${values.length}`);
      }
      if (options?.startAfter) {
        values.push(options.startAfter);
        conditions.push(`name > $${values.length}`);
      }
      const orderBy = options?.sortColumn ? ` ORDER BY ${(0, import_database.quoteIdentifier)(options.sortColumn)} ${normalizeSortOrder(
        options.sortOrder
      )}` : "";
      let pagination = "";
      if (options?.limit !== void 0) {
        values.push(options.limit);
        pagination += ` LIMIT $${values.length}`;
      }
      if (options?.offset !== void 0) {
        values.push(options.offset);
        pagination += ` OFFSET $${values.length}`;
      }
      const result = await this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.buckets
            ${conditions.length ? `WHERE ${conditions.join(" AND ")}` : ""}
            ${orderBy}
            ${pagination}
          `,
          values
        },
        signal
      );
      return result.rows;
    });
  }
  async listMultipartUploads(bucketId, options) {
    const hasRawPrefixParam = options?.deltimeter ? await this.hasMigration("list-objects-with-versions") : false;
    return this.runQuery("ListMultipartsUploads", async (db, signal) => {
      if (!options?.deltimeter) {
        const conditions = ["bucket_id = $1"];
        const values = [bucketId];
        if (options?.prefix) {
          values.push(`${escapeLike(options.prefix)}%`);
          conditions.push(`key COLLATE "C" LIKE $${values.length}`);
        }
        if (options?.nextUploadKeyToken) {
          values.push(options.nextUploadKeyToken);
          const keyMarkerIndex = values.length;
          if (options.nextUploadToken) {
            values.push(options.nextUploadToken);
            conditions.push(
              `(key COLLATE "C" > $${keyMarkerIndex} OR (key COLLATE "C" = $${keyMarkerIndex} AND COALESCE((created_at, id COLLATE "C") > (
                SELECT marker.created_at, marker.id COLLATE "C"
                FROM storage.s3_multipart_uploads AS marker
                WHERE marker.bucket_id = $1
                  AND marker.key COLLATE "C" = $${keyMarkerIndex}
                  AND marker.id = $${values.length}
              ), TRUE)))`
            );
          } else {
            conditions.push(`key COLLATE "C" > $${keyMarkerIndex}`);
          }
        }
        values.push(options?.maxKeys || 100);
        const result2 = await this.query(
          db,
          {
            text: `
              SELECT id, key, created_at
              FROM storage.s3_multipart_uploads
              WHERE ${conditions.join(" AND ")}
              ORDER BY key COLLATE "C", created_at, id COLLATE "C"
              LIMIT $${values.length}
            `,
            values
          },
          signal
        );
        return result2.rows;
      }
      const result = await this.query(
        db,
        {
          text: `select * from storage.list_multipart_uploads_with_delimiter($1,$2,$3,$4,$5,$6${hasRawPrefixParam ? ",$7" : ""})`,
          values: [
            bucketId,
            options?.prefix ? escapeLike(options.prefix) : options?.prefix,
            options?.deltimeter,
            options?.maxKeys,
            options?.nextUploadKeyToken || "",
            options.nextUploadToken || "",
            ...hasRawPrefixParam ? [options?.prefix ?? ""] : []
          ]
        },
        signal
      );
      return result.rows;
    });
  }
  async updateBucket(bucketId, fields) {
    const entries = Object.entries(fields).filter(([, value]) => value !== void 0);
    if (entries.length === 0) {
      return;
    }
    if (fields.versioning_status === void 0 || !await this.hasMigration("object-versioning-core")) {
      return this.updateBucketFields(bucketId, entries);
    }
    return this.withTransaction(async (db) => {
      const currentBucket = await db.findBucketById(bucketId, "versioning_status", {
        forUpdate: true
      });
      const previousStatus = currentBucket.versioning_status ?? "DISABLED";
      const nextStatus = fields.versioning_status;
      if (nextStatus !== previousStatus && (nextStatus === "DISABLED" || previousStatus === "DISABLED" && nextStatus === "SUSPENDED")) {
        throw import_errors.ERRORS.InvalidParameter("versioning_status", {
          message: `Cannot transition bucket versioning status from ${previousStatus} to ${nextStatus}`
        });
      }
      return db.updateBucketFields(bucketId, entries);
    });
  }
  async updateBucketFields(bucketId, entries) {
    const result = await this.runQuery("UpdateBucket", async (db, signal) => {
      const values = entries.map(([, value]) => value);
      const setClause = entries.map(([column], index) => `${(0, import_database.quoteIdentifier)(column)} = $${index + 1}`).join(", ");
      const idParam = `$${entries.length + 1}`;
      return this.query(
        db,
        {
          text: `
            WITH previous_bucket AS (
              SELECT public FROM storage.buckets WHERE id = ${idParam}
            )
            UPDATE storage.buckets
            SET ${setClause}
            WHERE id = ${idParam}
            RETURNING (SELECT public FROM previous_bucket) AS public
          `,
          values: [...values, bucketId]
        },
        signal
      );
    });
    if (result.rowCount === 0) {
      throw import_errors.ERRORS.NoSuchBucket(bucketId);
    }
    return { previous: { public: result.rows[0].public } };
  }
  /**
   * Reads the bucket's versioning_status and runs fn against a transaction
   * that holds a shared lock on the bucket row for the duration. Concurrent
   * object writes can share this lock, while a versioning-status update must
   * wait until every write using the old status has completed.
   */
  async withLockedVersioningStatus(bucketId, fn, knownStatus) {
    if (knownStatus !== void 0) {
      return fn(this, knownStatus);
    }
    if (!await this.hasMigration("object-versioning-core")) {
      return fn(this, "DISABLED");
    }
    return this.withTransaction(async (db) => {
      const statusDb = db.asSuperUser();
      const bucket = await statusDb.findBucketById(bucketId, "versioning_status", {
        forShare: true
      });
      return fn(db, bucket.versioning_status ?? "DISABLED");
    });
  }
  /**
   * Writes the new current row for a key, using the strategy appropriate for
   * the bucket's versioning status. Shared by real uploads (upsertObject) and
   * "delete without a versionId" (which just writes a delete-marker as the
   * new current row instead of physically deleting anything).
   */
  async writeCurrentVersion(operationName, bucketId, name, versioningStatus, row, probe = false) {
    const hasVersioning = await this.hasMigration("object-versioning-core");
    const objectData = this.normalizeRecordColumns({
      name,
      bucket_id: bucketId,
      owner: (0, import_limits.isUuid)(row.owner || "") ? row.owner : void 0,
      owner_id: row.owner,
      metadata: row.metadata,
      user_metadata: row.user_metadata,
      version: row.version,
      ...hasVersioning ? {
        is_delete_marker: row.is_delete_marker,
        // A probe row is versioned so it can only conflict with the
        // current-version arbiter, never with the null-version index.
        is_versioned: probe || versioningStatus === "ENABLED"
      } : {}
    });
    const insert = buildInsert(objectData);
    const updateRecord = objectData;
    const updateClauses = Object.keys(updateRecord).filter(
      (column) => updateRecord[column] !== void 0 && column !== "name" && column !== "bucket_id"
    ).map((column) => `${(0, import_database.quoteIdentifier)(column)} = EXCLUDED.${(0, import_database.quoteIdentifier)(column)}`);
    const probeUpdateClauses = updateClauses.filter(
      (clause) => !clause.startsWith('"is_versioned"') && !clause.startsWith('"is_delete_marker"')
    );
    let conflictClause = "";
    if (versioningStatus === "SUSPENDED") {
      conflictClause = `
        ON CONFLICT (bucket_id, name COLLATE "C") WHERE NOT is_versioned
        DO UPDATE SET ${[...updateClauses, "archived_at = NULL"].join(", ")}
      `;
    } else if (versioningStatus === "DISABLED") {
      const conflictTarget = await this.hasMigration("objects-current-version-index") ? 'ON CONFLICT (bucket_id, name COLLATE "C") WHERE archived_at IS NULL' : "ON CONFLICT (name, bucket_id)";
      conflictClause = `${conflictTarget} DO UPDATE SET ${(probe ? probeUpdateClauses : updateClauses).join(", ")}`;
    }
    const trimReturning = this.isPermissionProbe;
    const readReplaced = !trimReturning && versioningStatus !== "ENABLED";
    const returningClause = trimReturning ? "bucket_id, name, version" : readReplaced ? `*, ${replacedRowColumns(hasVersioning)}` : "*";
    const result = await this.runQuery(operationName, async (db, signal) => {
      if (versioningStatus !== "DISABLED") {
        await this.archiveCurrentVersions(db, bucketId, [name], versioningStatus, signal);
      }
      const written = await this.query(
        db,
        {
          text: `
            INSERT INTO storage.objects (${insert.columns})
            VALUES (${insert.placeholders})
            ${conflictClause}
            RETURNING ${returningClause}
          `,
          values: insert.values
        },
        signal
      );
      assertObjectWriteCount(written.rows.length, 1);
      assertStoredIdentity(written.rows[0], { bucket_id: bucketId, name, version: row.version });
      return written;
    });
    return readReplaced ? withReplacedRow(result.rows[0]) : result.rows[0];
  }
  async archiveCurrentVersions(db, bucketId, names, versioningStatus, signal) {
    const current = `
      bucket_id = $1
        AND name COLLATE "C" = ANY($2::text[])
        AND archived_at IS NULL
        ${versioningStatus === "SUSPENDED" ? "AND is_versioned" : ""}
    `;
    const result = await this.query(
      db,
      {
        text: `
          WITH archived AS (
            UPDATE storage.objects SET archived_at = clock_timestamp()
            WHERE ${current}
            RETURNING 1
          )
          SELECT
            (SELECT count(*) FROM storage.objects WHERE ${current})::int AS expected,
            (SELECT count(*) FROM archived)::int AS actual
        `,
        values: [bucketId, names]
      },
      signal
    );
    const { expected, actual } = result.rows[0];
    assertObjectWriteCount(actual, expected);
  }
  async assertVersionsPromoted(db, bucketId, names, promoted, signal) {
    if (promoted >= names.length) {
      return;
    }
    const result = await this.query(
      db,
      {
        text: `
          SELECT count(DISTINCT name)::int AS remaining
          FROM storage.objects
          WHERE bucket_id = $1 AND name COLLATE "C" = ANY($2::text[])
        `,
        values: [bucketId, names]
      },
      signal
    );
    assertObjectWriteCount(promoted, result.rows[0].remaining);
  }
  async upsertObject(data, options = {}) {
    const bucketId = data.bucket_id;
    const row = {
      owner: data.owner,
      metadata: data.metadata,
      user_metadata: data.user_metadata,
      version: data.version,
      is_delete_marker: false
    };
    if (options.currentVersion) {
      return this.writeCurrentVersion(
        "UpsertObjectProbe",
        bucketId,
        data.name,
        "DISABLED",
        row,
        true
      );
    }
    return this.withLockedVersioningStatus(
      bucketId,
      (db, versioningStatus) => db.writeCurrentVersion("UpsertObject", bucketId, data.name, versioningStatus, row),
      options.versioningStatus
    );
  }
  async updateObject(bucketId, name, data, currentVersion) {
    const objectData = this.normalizeRecordColumns({
      name: data.name,
      bucket_id: data.bucket_id,
      owner: (0, import_limits.isUuid)(data.owner || "") ? data.owner : void 0,
      owner_id: data.owner,
      metadata: data.metadata,
      user_metadata: data.user_metadata,
      version: data.version
    });
    const update = buildUpdate(objectData);
    const conditions = [
      `bucket_id = $${update.values.length + 1}`,
      `name COLLATE "C" = $${update.values.length + 2}`
    ];
    const values = [...update.values, bucketId, name];
    if (currentVersion !== void 0) {
      values.push(currentVersion);
      conditions.push(`version = $${values.length}`);
    } else if (await this.hasMigration("object-versioning-core")) {
      conditions.push("archived_at IS NULL");
    }
    const where = conditions.join(" AND ");
    const result = await this.runQuery("UpdateObject", async (db, signal) => {
      const updated = await this.query(
        db,
        {
          text: `
            WITH target AS (
              SELECT 1 FROM storage.objects WHERE ${where} FOR UPDATE
            ),
            updated AS (
              UPDATE storage.objects
              SET ${update.setClause}
              WHERE ${where}
              RETURNING id, bucket_id, name, version
            )
            SELECT (SELECT count(*)::int FROM target) AS selected_count, updated.*
            FROM (SELECT 1) AS one
            LEFT JOIN updated ON true
          `,
          values
        },
        signal
      );
      const row = updated.rows[0];
      if (row.id === null) {
        if (row.selected_count > 0) {
          throw objectWriteRejected();
        }
        throw import_errors.ERRORS.NoSuchKey(name);
      }
      assertStoredIdentity(row, data);
      return updated;
    });
    const { selected_count: _selectedCount, ...object } = result.rows[0];
    return object;
  }
  async createObject(data) {
    try {
      const object = this.normalizeRecordColumns({
        name: data.name,
        owner: (0, import_limits.isUuid)(data.owner || "") ? data.owner : void 0,
        owner_id: data.owner,
        bucket_id: data.bucket_id,
        metadata: data.metadata,
        version: data.version,
        user_metadata: data.user_metadata
      });
      await this.runQuery("CreateObject", async (db, signal) => {
        const insert = buildInsert(object);
        const result = await this.query(
          db,
          {
            text: `
              INSERT INTO storage.objects (${insert.columns})
              VALUES (${insert.placeholders})
            `,
            values: insert.values
          },
          signal
        );
        assertObjectWriteCount(result.rowCount ?? 0, 1);
        return result;
      });
      return object;
    } catch (e) {
      if ((0, import_errors.isStorageError)(import_errors.ErrorCode.ResourceAlreadyExists, e)) {
        throw import_errors.ERRORS.KeyAlreadyExists(data.name, e);
      }
      throw e;
    }
  }
  async deleteObject(bucketId, objectName, version, options = {}) {
    if (version === void 0) {
      const marker = await this.withLockedVersioningStatus(
        bucketId,
        async (db, versioningStatus) => {
          if (versioningStatus === "DISABLED") {
            return void 0;
          }
          return db.writeCurrentVersion("DeleteObject", bucketId, objectName, versioningStatus, {
            owner: options.owner,
            version: (0, import_node_crypto.randomUUID)(),
            is_delete_marker: true,
            metadata: null,
            user_metadata: null
          });
        },
        options.versioningStatus
      );
      if (marker !== void 0) {
        return { deleted: marker };
      }
    }
    const conditions = ['name COLLATE "C" = $1', "bucket_id = $2"];
    const values = [objectName, bucketId];
    if (version === null) {
      conditions.push("version IS NULL");
    } else if (version !== void 0) {
      values.push(version);
      conditions.push(`version = $${values.length}`);
    } else if (await this.hasMigration("object-versioning-core")) {
      conditions.push("archived_at IS NULL");
    }
    const returningColumns = await this.deleteReturningColumns(
      !options.skipPromotion && version !== void 0
    );
    return this.runQuery("Delete Object", async (db, signal) => {
      const deleted = await this.query(
        db,
        {
          text: `
            DELETE FROM storage.objects
            WHERE ${conditions.join(" AND ")}
            RETURNING ${returningColumns}
          `,
          values
        },
        signal
      );
      const object = deleted.rows[0];
      let promoted;
      if (object?.archived_at === null && version !== void 0 && !options.skipPromotion && await this.hasMigration("object-versioning-core")) {
        const promotedResult = await this.query(
          db,
          {
            text: `
              UPDATE storage.objects
              SET archived_at = NULL
              WHERE id = (
                SELECT id
                FROM storage.objects
                WHERE bucket_id = $1 AND name COLLATE "C" = $2
                ORDER BY archived_at DESC NULLS LAST, created_at DESC, version DESC
                LIMIT 1
                FOR UPDATE
              )
              RETURNING *
            `,
            values: [bucketId, objectName]
          },
          signal
        );
        assertPromotedRows(promotedResult.rows, bucketId, [objectName]);
        await this.assertVersionsPromoted(
          db,
          bucketId,
          [objectName],
          promotedResult.rowCount ?? 0,
          signal
        );
        promoted = promotedResult.rows[0];
      }
      return { deleted: object, promoted };
    });
  }
  /**
   * Batched equivalent of writeCurrentVersion's delete-marker path - used by
   * bulk deleteObjects (by: 'name') under ENABLED/SUSPENDED, never by the
   * admin by: 'id' sweep, which always hard-deletes regardless of versioning
   * status.
   */
  async writeDeleteMarkers(bucketId, names, versioningStatus, owner) {
    const uniqueNames = [...new Set(names)];
    const versions = uniqueNames.map(() => (0, import_node_crypto.randomUUID)());
    const ownerUuid = (0, import_limits.isUuid)(owner || "") ? owner : null;
    const trimReturning = this.isPermissionProbe;
    const readReplaced = !trimReturning && versioningStatus !== "ENABLED";
    const returningClause = trimReturning ? "bucket_id, name, version" : readReplaced ? `*, ${replacedRowColumns(true)}` : "*";
    const result = await this.runQuery("DeleteObjectsWriteMarkers", async (db, signal) => {
      await this.archiveCurrentVersions(db, bucketId, uniqueNames, versioningStatus, signal);
      const markers = await this.query(
        db,
        {
          text: `
            INSERT INTO storage.objects (bucket_id, name, version, is_delete_marker, is_versioned, owner, owner_id)
            SELECT $1, t.name, t.version, true, $4, $5::uuid, $6::text
            FROM unnest($2::text[], $3::text[]) AS t(name, version)
            ${versioningStatus === "SUSPENDED" ? `ON CONFLICT (bucket_id, name COLLATE "C") WHERE NOT is_versioned
                   DO UPDATE SET
                     version = EXCLUDED.version,
                     is_delete_marker = true,
                     metadata = NULL,
                     user_metadata = NULL,
                     owner = EXCLUDED.owner,
                     owner_id = EXCLUDED.owner_id,
                     archived_at = NULL` : ""}
            RETURNING ${returningClause}
          `,
          values: [
            bucketId,
            uniqueNames,
            versions,
            versioningStatus === "ENABLED",
            ownerUuid,
            owner ?? null
          ]
        },
        signal
      );
      assertObjectWriteCount(markers.rows.length, uniqueNames.length);
      const markerVersions = new Map(uniqueNames.map((name, i) => [name, versions[i]]));
      for (const marker of markers.rows) {
        const version = markerVersions.get(marker.name);
        if (version === void 0) {
          throw objectWriteRejected();
        }
        assertStoredIdentity(marker, { bucket_id: bucketId, name: marker.name, version });
      }
      return markers;
    });
    return readReplaced ? result.rows.map(withReplacedRow) : result.rows;
  }
  async deleteObjects(bucketId, objectNames, by = "name", options = {}) {
    if (objectNames.length === 0) {
      return [];
    }
    if (by === "name" && !options.skipDeleteMarkers) {
      const markers = await this.withLockedVersioningStatus(
        bucketId,
        async (db, versioningStatus) => {
          if (versioningStatus === "DISABLED") {
            return void 0;
          }
          return db.writeDeleteMarkers(bucketId, objectNames, versioningStatus, options.owner);
        },
        options.versioningStatus
      );
      if (markers !== void 0) {
        return markers;
      }
    }
    const targetColumn = by === "name" ? 'name COLLATE "C"' : (0, import_database.quoteIdentifier)(String(by));
    const conditions = ["bucket_id = $1", `${targetColumn} = ANY($2)`];
    const versioned = await this.hasMigration("object-versioning-core");
    if (by === "name" && versioned) {
      conditions.push("archived_at IS NULL");
    }
    const orderedLock = by === "id" ? `WITH locked AS MATERIALIZED (
              SELECT id FROM storage.objects
              WHERE ${conditions.join(" AND ")}
              ORDER BY name COLLATE "C"${versioned ? ', version COLLATE "C"' : ""}
              FOR UPDATE
            )` : "";
    const returningColumns = this.isPermissionProbe ? by === "name" ? "name" : `${(0, import_database.quoteIdentifier)(String(by))}, name` : "*";
    const result = await this.runQuery("DeleteObjects", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            ${orderedLock}
            DELETE FROM storage.objects
            WHERE ${orderedLock ? "id IN (SELECT id FROM locked)" : conditions.join(" AND ")}
            RETURNING ${returningColumns}
          `,
          values: [bucketId, objectNames]
        },
        signal
      );
    });
    return result.rows;
  }
  async deleteObjectVersions(bucketId, objectNames, options = {}) {
    if (objectNames.length === 0) {
      return { deleted: [], promoted: [] };
    }
    const returningColumns = await this.deleteReturningColumns(!options.skipPromotion);
    return this.runQuery("DeleteObjects", async (db, signal) => {
      const names = objectNames.map((entry) => entry.name);
      const versions = objectNames.map((entry) => entry.version);
      const deleted = await this.query(
        db,
        {
          text: `
            DELETE FROM storage.objects
            WHERE bucket_id = $1
              AND (name COLLATE "C", version) IN (SELECT * FROM unnest($2::text[], $3::text[]))
            RETURNING ${returningColumns}
          `,
          values: [bucketId, names, versions]
        },
        signal
      );
      let promoted = [];
      if (!options.skipPromotion && deleted.rows.some((object) => object.archived_at === null) && await this.hasMigration("object-versioning-core")) {
        const namesToPromote = [
          ...new Set(
            deleted.rows.filter((object) => object.archived_at === null).map((object) => object.name)
          )
        ];
        const promotedResult = await this.query(
          db,
          {
            text: `
              UPDATE storage.objects AS target
              SET archived_at = NULL
              FROM unnest($2::text[]) AS promoted(name)
              CROSS JOIN LATERAL (
                SELECT candidate.id
                FROM storage.objects AS candidate
                WHERE candidate.bucket_id = $1 AND candidate.name COLLATE "C" = promoted.name
                ORDER BY candidate.archived_at DESC NULLS LAST, candidate.created_at DESC, candidate.version DESC
                LIMIT 1
                FOR UPDATE
              ) AS next_version
              WHERE target.id = next_version.id
              RETURNING target.*
            `,
            values: [bucketId, namesToPromote]
          },
          signal
        );
        assertPromotedRows(promotedResult.rows, bucketId, namesToPromote);
        await this.assertVersionsPromoted(
          db,
          bucketId,
          namesToPromote,
          promotedResult.rowCount ?? 0,
          signal
        );
        promoted = promotedResult.rows;
      }
      return { deleted: deleted.rows, promoted };
    });
  }
  async updateObjectOwner(bucketId, objectName, owner) {
    const conditions = ["bucket_id = $3", 'name COLLATE "C" = $4'];
    if (await this.hasMigration("object-versioning-core")) {
      conditions.push("archived_at IS NULL");
    }
    const result = await this.runQuery("UpdateObjectOwner", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            UPDATE storage.objects
            SET
              last_accessed_at = now(),
              owner = $1,
              owner_id = $2
            WHERE ${conditions.join(" AND ")}
            RETURNING *
          `,
          values: [(0, import_limits.isUuid)(owner || "") ? owner : null, owner, bucketId, objectName]
        },
        signal
      );
    });
    const object = result.rows[0];
    if (!object) {
      throw import_errors.ERRORS.NoSuchKey(objectName);
    }
    return object;
  }
  async findObject(bucketId, objectName, columns = "id", filters, version) {
    const selectedColumns = (0, import_columns.selectColumns)(columns, await this.getObjectColumnPolicy());
    const conditions = ['name COLLATE "C" = $1', "bucket_id = $2"];
    const values = [objectName, bucketId];
    const hasVersioning = await this.hasMigration("object-versioning-core");
    if (version === null) {
      conditions.push("version IS NULL");
    } else if (version !== void 0) {
      values.push(version);
      conditions.push(`version = $${values.length}`);
    } else if (hasVersioning && !filters?.includeNoncurrent) {
      conditions.push("archived_at IS NULL");
    }
    if (hasVersioning && filters?.excludeDeleteMarkers) {
      conditions.push("is_delete_marker = false");
    }
    if (hasVersioning && filters?.isVersioned !== void 0) {
      values.push(filters.isVersioned);
      conditions.push(`is_versioned = $${values.length}`);
    }
    const result = await this.runQuery("FindObject", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.objects
            WHERE ${conditions.join(" AND ")}
            LIMIT 1
            ${objectLockClause(filters)}
          `,
          values
        },
        signal
      );
    });
    const object = result.rows[0];
    if (!object && !filters?.dontErrorOnEmpty) {
      throw import_errors.ERRORS.NoSuchKey(objectName);
    }
    return object;
  }
  async findObjects(bucketId, objectNames, columns = "id", filters = {}) {
    if (objectNames.length === 0) {
      return [];
    }
    const selectedColumns = (0, import_columns.selectColumns)(columns, await this.getObjectColumnPolicy());
    const conditions = ["bucket_id = $1", 'name COLLATE "C" = ANY($2::text[])'];
    const shouldLock = filters.forUpdate || filters.forShare || filters.forKeyShare;
    if (await this.hasMigration("object-versioning-core")) {
      conditions.push("archived_at IS NULL");
      if (filters.excludeDeleteMarkers) {
        conditions.push("is_delete_marker = false");
      }
    }
    const result = await this.runQuery("FindObjects", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.objects
            WHERE ${conditions.join(" AND ")}
            ${shouldLock ? 'ORDER BY name COLLATE "C"' : ""}
            ${objectLockClause(filters)}
          `,
          values: [bucketId, objectNames]
        },
        signal
      );
    });
    return result.rows;
  }
  /**
   * Finds the current row for each name and the exact row for each
   * (name, version) pair in one statement. Rows are ordered by (name, version)
   * so a locking read acquires its row locks in one deterministic order across
   * both target forms.
   */
  async findObjectTargets(bucketId, targets, columns = "id", filters = {}) {
    const names = [...new Set(targets.names)];
    const versionKeys = /* @__PURE__ */ new Set();
    const versions = targets.versions.filter((target) => {
      const key = `${target.name}\0${target.version}`;
      if (versionKeys.has(key)) {
        return false;
      }
      versionKeys.add(key);
      return true;
    });
    if (names.length === 0 && versions.length === 0) {
      return [];
    }
    const selectedColumns = (0, import_columns.selectColumns)(columns, await this.getObjectColumnPolicy());
    const hasVersioning = await this.hasMigration("object-versioning-core");
    const shouldLock = filters.forUpdate || filters.forShare || filters.forKeyShare;
    const values = [bucketId];
    const targetPredicates = [];
    if (names.length > 0) {
      values.push(names);
      targetPredicates.push(
        `(name COLLATE "C" = ANY($${values.length}::text[])${hasVersioning ? " AND archived_at IS NULL" : ""})`
      );
    }
    if (versions.length > 0) {
      values.push(
        versions.map((target) => target.name),
        versions.map((target) => target.version)
      );
      targetPredicates.push(
        `(name COLLATE "C", version) IN (SELECT * FROM unnest($${values.length - 1}::text[], $${values.length}::text[]))`
      );
    }
    const targetCondition = targetPredicates.length > 1 ? `id IN (${targetPredicates.map(
      (predicate) => `SELECT id FROM storage.objects WHERE bucket_id = $1 AND ${predicate}`
    ).join(" UNION ALL ")})` : targetPredicates[0];
    const conditions = ["bucket_id = $1", targetCondition];
    if (hasVersioning && filters.excludeDeleteMarkers) {
      conditions.push("is_delete_marker = false");
    }
    const result = await this.runQuery("FindObjectTargets", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.objects
            WHERE ${conditions.join(" AND ")}
            ${shouldLock ? 'ORDER BY name COLLATE "C", version' : ""}
            ${objectLockClause(filters)}
          `,
          values
        },
        signal
      );
    });
    return result.rows;
  }
  async findObjectVersions(bucketId, obj, columns = "name, version", filters = {}) {
    if (obj.length === 0) {
      return [];
    }
    const selectedColumns = (0, import_columns.selectColumns)(columns, await this.getObjectColumnPolicy());
    const shouldLock = filters.forUpdate || filters.forShare || filters.forKeyShare;
    const result = await this.runQuery("FindObjectVersions", async (db, signal) => {
      const { placeholders, values } = buildTupleValues(obj);
      return this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.objects
            WHERE bucket_id = $1
              AND (name COLLATE "C", version) IN (${placeholders})
            ${shouldLock ? 'ORDER BY name COLLATE "C", version' : ""}
            ${objectLockClause(filters)}
          `,
          values: [bucketId, ...values]
        },
        signal
      );
    });
    return result.rows;
  }
  async mustLockObject(bucketId, objectName, version) {
    return this.runQuery("MustLockObject", async (db, signal) => {
      const hash = objectLockHash(bucketId, objectName, version);
      const result = await this.query(
        db,
        {
          text: "SELECT pg_try_advisory_xact_lock($1)",
          values: [hash]
        },
        signal
      );
      const lockAcquired = result.rows[0]?.pg_try_advisory_xact_lock || false;
      if (!lockAcquired) {
        throw import_errors.ERRORS.ResourceLocked();
      }
      return true;
    });
  }
  async waitObjectLock(bucketId, objectName, version, opts) {
    return this.runQuery("WaitObjectLock", async (db, signal) => {
      const hash = objectLockHash(bucketId, objectName, version);
      const lockTimeout = opts?.timeout;
      if (lockTimeout && lockTimeout > 0) {
        if (this.isMultigresDatabase()) {
          await this.waitObjectLockWithTopLevelLockTimeout(
            db,
            { text: "SELECT pg_advisory_xact_lock($1) OFFSET 1", values: [hash] },
            lockTimeout,
            signal
          );
          return true;
        }
        const query = `
          WITH previous_lock_timeout AS MATERIALIZED (
            SELECT current_setting('lock_timeout') AS value
          ),
          set_lock_timeout AS MATERIALIZED (
            SELECT
              set_config('lock_timeout', $2, true) AS applied_timeout,
              value
            FROM previous_lock_timeout
          ),
          acquire_lock AS MATERIALIZED (
            SELECT
              pg_advisory_xact_lock($1),
              applied_timeout,
              value
            FROM set_lock_timeout
          ),
          restore_lock_timeout AS MATERIALIZED (
            SELECT set_config('lock_timeout', value, true) AS restored_timeout
            FROM acquire_lock
          )
          SELECT true AS locked
          FROM restore_lock_timeout
          OFFSET 1
        `;
        try {
          await db.query(
            {
              text: query,
              values: [hash, `${lockTimeout}ms`]
            },
            { signal }
          );
        } catch (e) {
          if (isPgLockTimeoutError(e)) {
            throw import_errors.ERRORS.LockTimeout(e);
          }
          throw mapPgError(e, "WaitObjectLock CTE");
        }
        return true;
      }
      try {
        await db.query(
          {
            text: "SELECT pg_advisory_xact_lock($1) OFFSET 1",
            values: [hash]
          },
          { signal }
        );
      } catch (e) {
        if (isPgLockTimeoutError(e)) {
          throw import_errors.ERRORS.LockTimeout(e);
        }
        throw mapPgError(e, "SELECT pg_advisory_xact_lock($1)");
      }
      return true;
    });
  }
  /**
   * Acquires the advisory locks for every key in one statement. Keys are
   * deduplicated and locked in ascending hash order, so any two callers that
   * lock overlapping sets through this method cannot deadlock each other.
   * lock_timeout applies to each lock wait individually.
   */
  async waitObjectLocks(keys, opts) {
    const hashes = [
      ...new Set(keys.map((key) => objectLockHash(key.bucketId, key.objectName, key.version)))
    ].sort((left, right) => left - right);
    if (hashes.length === 0) {
      return true;
    }
    return this.runQuery("WaitObjectLocks", async (db, signal) => {
      const lockTimeout = opts?.timeout;
      const lockStatement = {
        text: "SELECT pg_advisory_xact_lock(t.key) FROM unnest($1::bigint[]) AS t(key)",
        values: [hashes]
      };
      if (lockTimeout && lockTimeout > 0) {
        if (this.isMultigresDatabase()) {
          await this.waitObjectLockWithTopLevelLockTimeout(db, lockStatement, lockTimeout, signal);
          return true;
        }
        const query = `
          WITH previous_lock_timeout AS MATERIALIZED (
            SELECT current_setting('lock_timeout') AS value
          ),
          set_lock_timeout AS MATERIALIZED (
            SELECT set_config('lock_timeout', $2, true) AS applied_timeout
            FROM previous_lock_timeout
          ),
          acquire_locks AS MATERIALIZED (
            SELECT pg_advisory_xact_lock(t.key) AS locked
            FROM set_lock_timeout, unnest($1::bigint[]) AS t(key)
          ),
          locked_keys AS MATERIALIZED (
            SELECT count(*) AS locked_count
            FROM acquire_locks
          ),
          restore_lock_timeout AS MATERIALIZED (
            SELECT
              set_config('lock_timeout', (SELECT value FROM previous_lock_timeout), true) AS restored_timeout,
              locked_count
            FROM locked_keys
          )
          SELECT locked_count
          FROM restore_lock_timeout
        `;
        let lockedCount;
        try {
          const result = await db.query(
            {
              text: query,
              values: [hashes, `${lockTimeout}ms`]
            },
            { signal }
          );
          lockedCount = Number(result.rows[0]?.locked_count ?? 0);
        } catch (e) {
          if (isPgLockTimeoutError(e)) {
            throw import_errors.ERRORS.LockTimeout(e);
          }
          throw mapPgError(e, "WaitObjectLocks CTE");
        }
        assertLockedCount(lockedCount, hashes.length);
        return true;
      }
      try {
        const result = await db.query(lockStatement, { signal });
        assertLockedCount(result.rowCount ?? 0, hashes.length);
      } catch (e) {
        if (isPgLockTimeoutError(e)) {
          throw import_errors.ERRORS.LockTimeout(e);
        }
        throw mapPgError(e, lockStatement.text);
      }
      return true;
    });
  }
  isMultigresDatabase() {
    return (this.options.databaseEngine ?? databaseEngine) === "multigres";
  }
  async waitObjectLockWithTopLevelLockTimeout(db, lockStatement, lockTimeout, signal) {
    let previousLockTimeout;
    try {
      const currentLockTimeout = await db.query(
        {
          text: `SELECT current_setting('lock_timeout') AS value`,
          values: []
        },
        { signal }
      );
      previousLockTimeout = currentLockTimeout.rows[0]?.value ?? "0";
      await db.query(
        {
          text: `SELECT set_config('lock_timeout', $1, true) OFFSET 1`,
          values: [`${lockTimeout}ms`]
        },
        { signal }
      );
    } catch (e) {
      throw mapPgError(e, "WaitObjectLock Multigres setup");
    }
    try {
      await db.query(lockStatement, { signal });
    } catch (e) {
      if (isPgLockTimeoutError(e)) {
        throw import_errors.ERRORS.LockTimeout(e);
      }
      throw mapPgError(e, "WaitObjectLock Multigres lock");
    }
    try {
      await db.query(
        {
          text: `SELECT set_config('lock_timeout', $1, true) OFFSET 1`,
          values: [previousLockTimeout]
        },
        { signal }
      );
    } catch (e) {
      throw mapPgError(e, "WaitObjectLock Multigres restore");
    }
  }
  async searchObjects(bucketId, prefix, options) {
    const hasVersioningStatus = await this.hasMigration("list-objects-with-versions");
    const noncurrentVersions = hasVersioningStatus ? options.noncurrentVersions ?? "exclude" : "exclude";
    const deleteMarkers = hasVersioningStatus ? options.deleteMarkers ?? "exclude" : "exclude";
    if (options.exactMatch) {
      return this.runQuery("SearchObjectsExactMatch", async (db, signal) => {
        const conditions = ["bucket_id = $1", 'name COLLATE "C" = $2'];
        const values = [bucketId, prefix];
        if (hasVersioningStatus) {
          conditions.push(...buildVersioningConditions(noncurrentVersions, deleteMarkers));
        }
        if (options.search) {
          values.push(`%${escapeLike(options.search)}%`);
          conditions.push(`name ILIKE $${values.length}`);
        }
        const sortColumn = (0, import_database.quoteIdentifier)(options.sortBy?.column ?? "name");
        const sortOrder = normalizeSortOrder(options.sortBy?.order);
        values.push(Math.min(options.limit || 100, SEARCH_OBJECTS_MAX_LIMIT));
        const limitPlaceholder = values.length;
        values.push(options.offset || 0);
        const offsetPlaceholder = values.length;
        const versionTiebreak = hasVersioningStatus ? `, archived_at DESC, COALESCE(version, '') ASC` : "";
        const result = await this.query(
          db,
          {
            text: `
              SELECT id, name, metadata, updated_at, created_at, last_accessed_at
                ${hasVersioningStatus ? ", version, archived_at, is_delete_marker, is_versioned" : ""}
              FROM storage.objects
              WHERE ${conditions.join(" AND ")}
              ORDER BY ${sortColumn} ${sortOrder}${versionTiebreak}
              LIMIT $${limitPlaceholder}
              OFFSET $${offsetPlaceholder}
            `,
            values
          },
          signal
        );
        return result.rows;
      });
    }
    return this.runQuery("SearchObjects", async (db, signal) => {
      const sortColumn = options.sortBy?.column ?? "name";
      const shouldEscapePattern = sortColumn !== "name";
      const safePrefix = shouldEscapePattern ? escapeLike(prefix) : prefix;
      const safeSearch = shouldEscapePattern ? escapeLike(options.search || "") : options.search || "";
      const values = [
        safePrefix,
        bucketId,
        options.limit || 100,
        (safePrefix + safeSearch).split("/").length,
        options.offset || 0,
        safeSearch,
        sortColumn,
        options.sortBy?.order ?? "asc"
      ];
      const paramPlaceholders = ["$1", "$2", "$3", "$4", "$5", "$6", "$7", "$8"];
      const columns = ["name", "id", "updated_at", "created_at", "last_accessed_at", "metadata"];
      if (hasVersioningStatus) {
        values.push(noncurrentVersions, deleteMarkers);
        paramPlaceholders.push("$9", "$10");
        columns.push("version", "archived_at", "is_delete_marker", "is_versioned");
      }
      const result = await this.query(
        db,
        {
          text: `select ${columns.join(",")} from storage.search(${paramPlaceholders.join(",")})`,
          values
        },
        signal
      );
      return result.rows;
    });
  }
  async createMultipartUpload(uploadId, bucketId, objectName, version, signature, owner, userMetadata, metadata) {
    return this.runQuery("CreateMultipartUpload", async (db, signal) => {
      const data = {
        id: uploadId,
        bucket_id: bucketId,
        key: objectName,
        version,
        upload_signature: signature,
        owner_id: owner,
        user_metadata: userMetadata
      };
      if (this.hasMultipartMetadataColumn()) {
        data.metadata = metadata;
      }
      const insert = buildInsert(this.normalizeRecordColumns(data));
      const result = await this.query(
        db,
        {
          text: `
            INSERT INTO storage.s3_multipart_uploads (${insert.columns})
            VALUES (${insert.placeholders})
            RETURNING *
          `,
          values: insert.values
        },
        signal
      );
      return result.rows[0];
    });
  }
  async findMultipartUpload(uploadId, columns = "id", options) {
    const selectedColumns = (0, import_columns.selectColumns)(columns, this.multipartColumnPolicy);
    const result = await this.runQuery("FindMultipartUpload", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT ${selectedColumns}
            FROM storage.s3_multipart_uploads
            WHERE id = $1
            LIMIT 1
            ${options?.forUpdate ? "FOR UPDATE" : ""}
          `,
          values: [uploadId]
        },
        signal
      );
    });
    const multipart = result.rows[0];
    if (!multipart) {
      throw import_errors.ERRORS.NoSuchUpload(uploadId);
    }
    return multipart;
  }
  async updateMultipartUploadProgress(uploadId, progress, signature) {
    return this.runQuery("UpdateMultipartUploadProgress", async (db, signal) => {
      await this.query(
        db,
        {
          text: `
            UPDATE storage.s3_multipart_uploads
            SET
              in_progress_size = $1,
              upload_signature = $2
            WHERE id = $3
          `,
          values: [progress, signature, uploadId]
        },
        signal
      );
    });
  }
  async deleteMultipartUpload(uploadId) {
    return this.runQuery("DeleteMultipartUpload", async (db, signal) => {
      await this.query(
        db,
        {
          text: `
            DELETE FROM storage.s3_multipart_uploads
            WHERE id = $1
          `,
          values: [uploadId]
        },
        signal
      );
    });
  }
  async insertUploadPart(part) {
    return this.runQuery("InsertUploadPart", async (db, signal) => {
      const insert = buildInsert(part);
      const result = await this.query(
        db,
        {
          text: `
            INSERT INTO storage.s3_multipart_uploads_parts (${insert.columns})
            VALUES (${insert.placeholders})
            RETURNING *
          `,
          values: insert.values
        },
        signal
      );
      return result.rows[0];
    });
  }
  async listParts(uploadId, options) {
    const result = await this.runQuery("ListParts", async (db, signal) => {
      const conditions = ["upload_id = $1"];
      const values = [uploadId];
      if (options.afterPart) {
        values.push(options.afterPart);
        conditions.push(`part_number > $${values.length}`);
      }
      values.push(options.maxParts);
      return this.query(
        db,
        {
          text: `
            SELECT DISTINCT ON (part_number) etag, part_number, size, upload_id, created_at
            FROM storage.s3_multipart_uploads_parts
            WHERE ${conditions.join(" AND ")}
            ORDER BY part_number, created_at DESC
            LIMIT $${values.length}
          `,
          values
        },
        signal
      );
    });
    return result.rows;
  }
  async createS3KeysTempTable(tableName) {
    await this.runUnscopedQuery("CreateS3KeysTempTable", async (db, signal) => {
      await this.dropStaleS3KeysScratchTables(db, signal);
      await this.query(
        db,
        `
          CREATE UNLOGGED TABLE IF NOT EXISTS ${quoteS3KeysScratchTable(tableName)} (
            key TEXT COLLATE "C" PRIMARY KEY,
            size BIGINT NOT NULL
          )
        `,
        signal
      );
    });
  }
  async dropStaleS3KeysScratchTables(db, signal) {
    const staleBefore = Date.now() - S3_KEYS_SCRATCH_TABLE_MAX_AGE_MS;
    const result = await this.query(
      db,
      {
        text: `
          SELECT c.relname AS table_name
          FROM pg_class c
          INNER JOIN pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = $1
            AND c.relkind = 'r'
            AND c.relpersistence = 'u'
            AND c.relname ~ $2
            AND (regexp_match(c.relname, $2))[1]::bigint < $3
        `,
        values: [S3_KEYS_SCRATCH_TABLE_SCHEMA, S3_KEYS_SCRATCH_TABLE_PATTERN, staleBefore]
      },
      signal
    );
    for (const { table_name } of result.rows) {
      await this.query(
        db,
        `DROP TABLE IF EXISTS ${(0, import_database.quoteQualifiedIdentifier)(
          `${S3_KEYS_SCRATCH_TABLE_SCHEMA}.${table_name}`
        )}`,
        signal
      );
    }
  }
  async dropS3KeysTempTable(tableName) {
    await this.runUnscopedQuery("DropS3KeysTempTable", async (db, signal) => {
      await this.query(db, `DROP TABLE IF EXISTS ${quoteS3KeysScratchTable(tableName)}`, signal);
    });
  }
  async listS3KeysFromTempTable(tableName, nextItem, limit) {
    const result = await this.runUnscopedQuery("ListS3KeysFromTempTable", async (db, signal) => {
      const conditions = [];
      const values = [];
      if (nextItem) {
        values.push(nextItem);
        conditions.push(`key > $${values.length}`);
      }
      values.push(limit);
      return this.query(
        db,
        {
          text: `
            SELECT key, size
            FROM ${quoteS3KeysScratchTable(tableName)}
            ${conditions.length ? `WHERE ${conditions.join(" AND ")}` : ""}
            ORDER BY key ASC
            LIMIT $${values.length}
          `,
          values
        },
        signal
      );
    });
    return result.rows;
  }
  async findS3KeysInTempTable(tableName, keys) {
    if (keys.length === 0) {
      return [];
    }
    const result = await this.runUnscopedQuery("FindS3KeysInTempTable", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT key
            FROM ${quoteS3KeysScratchTable(tableName)}
            WHERE key = ANY($1::text[])
          `,
          values: [keys]
        },
        signal
      );
    });
    return result.rows;
  }
  async insertS3KeysIntoTempTable(tableName, keys) {
    if (keys.length === 0) {
      return;
    }
    await this.runUnscopedQuery("InsertS3KeysIntoTempTable", async (db, signal) => {
      const values = [];
      const placeholders = [];
      for (let index = 0; index < keys.length; index++) {
        const key = keys[index];
        placeholders.push(`($${index * 2 + 1}, $${index * 2 + 2})`);
        values.push(key.key, key.size);
      }
      await this.query(
        db,
        {
          text: `
            INSERT INTO ${quoteS3KeysScratchTable(tableName)} (key, size)
            VALUES ${placeholders.join(", ")}
            ON CONFLICT DO NOTHING
          `,
          values
        },
        signal
      );
    });
  }
  async healthcheck() {
    if (databaseHealthcheckUnscoped) {
      await this.runUnscopedQuery("Healthcheck", healthcheckProbe, HEALTHCHECK_QUERY_OPTIONS);
    } else {
      await this.runQuery("Healthcheck", healthcheckProbe);
    }
  }
  destroyConnection() {
    this.connection.dispose();
  }
  /**
   * Excludes columns selection if a specific migration wasn't run.
   */
  normalizeRecordColumns(columns) {
    if (this.supportsCustomMetadataColumns) {
      return columns;
    }
    const normalizedColumns = {};
    for (const column in columns) {
      if (column === "user_metadata" || !Object.hasOwn(columns, column)) {
        continue;
      }
      normalizedColumns[column] = columns[column];
    }
    return normalizedColumns;
  }
  hasMultipartMetadataColumn() {
    return this.supportsMultipartMetadataColumn;
  }
  async runQuery(queryName, fn) {
    const startTime = performance.now();
    const abortSignal = this.connection.getAbortSignal();
    let tnx = this.options.tnx;
    const needsNewTransaction = !tnx;
    const restoreParentTransactionScope = needsNewTransaction && this.hasDifferentScopeThanParent();
    const scope = needsNewTransaction ? {} : this.options.scope ?? {};
    let scopeAtEntry;
    let scopeToRestore;
    let savepoint;
    let savepointEstablished = false;
    try {
      if (needsNewTransaction) {
        tnx = await this.connection.transaction();
      }
      if (!tnx) {
        throw import_errors.ERRORS.InternalError(void 0, "Could not create transaction");
      }
      if (needsNewTransaction) {
        await this.applyScope(tnx, scope);
      } else if (this.scopeSwitchNeeded(this.options.scope)) {
        scopeAtEntry = scope.applied;
        scopeToRestore = scopeAtEntry ?? this.options.parentConnection;
        savepoint = (0, import_database.nextSavepointName)(tnx, STORAGE_SAVEPOINT_PREFIX);
        await createSavepoint(tnx, savepoint);
        savepointEstablished = true;
        await this.applyScope(tnx, scope);
      }
      const result = await fn(tnx, abortSignal);
      if (needsNewTransaction) {
        await tnx.commit();
      } else if (savepoint) {
        if (scopeToRestore) {
          await this.applyScope(tnx, scope, scopeToRestore);
        }
        await tnx.query(`RELEASE SAVEPOINT ${savepoint}`);
      }
      return result;
    } catch (e) {
      if (savepointEstablished && savepoint && tnx && !tnx.isCompleted()) {
        try {
          await rollbackSavepoint(tnx, savepoint);
          scope.applied = scopeAtEntry;
        } catch (rollbackError) {
          scope.applied = void 0;
          import_monitoring.logSchema.warning(import_monitoring.logger, "[StoragePgDB] Failed to rollback savepoint", {
            type: "db",
            tenantId: this.tenantId,
            project: this.tenantId,
            reqId: this.reqId,
            sbReqId: this.sbReqId,
            error: rollbackError,
            metadata: JSON.stringify({
              queryName,
              savepoint
            })
          });
        }
      } else if (needsNewTransaction && tnx && !tnx.isCompleted()) {
        try {
          await tnx.rollback();
        } catch (rollbackError) {
          import_monitoring.logSchema.warning(import_monitoring.logger, "[StoragePgDB] Failed to rollback transaction", {
            type: "db",
            tenantId: this.tenantId,
            project: this.tenantId,
            reqId: this.reqId,
            sbReqId: this.sbReqId,
            error: rollbackError,
            metadata: JSON.stringify({
              queryName,
              originalError: String(e)
            })
          });
        }
      }
      throw mapPgErrorWithQueryName(e, queryName);
    } finally {
      try {
        if (restoreParentTransactionScope) {
          await this.restoreParentScopeSafely(queryName);
        }
      } finally {
        recordDbQueryDuration(queryName, startTime);
      }
    }
  }
  async restoreParentScopeSafely(queryName) {
    const parentConnection = this.options.parentConnection;
    const parentTnx = this.options.parentTnx;
    if (!parentConnection || !parentTnx || parentTnx.isCompleted()) {
      return;
    }
    try {
      await parentConnection.setScope(parentTnx);
      if (this.options.scope) {
        this.options.scope.applied = parentConnection;
      }
    } catch (error) {
      import_monitoring.logSchema.error(import_monitoring.logger, "[StoragePgDB] Failed to restore parent transaction scope", {
        type: "db",
        tenantId: this.tenantId,
        project: this.tenantId,
        reqId: this.reqId,
        sbReqId: this.sbReqId,
        error,
        metadata: JSON.stringify({
          queryName,
          role: this.connection.role,
          parentRole: parentConnection.role,
          errorName: error instanceof Error ? error.name : void 0,
          errorMessage: error instanceof Error ? error.message : String(error),
          errorCode: error instanceof Error ? error.code : void 0
        })
      });
    }
  }
  async runUnscopedQuery(queryName, fn, options) {
    const startTime = performance.now();
    const requestAbortSignal = this.connection.getAbortSignal();
    const timeoutMs = normalizeTimeoutMs(options?.timeoutMs);
    let controller;
    let timer;
    let onRequestAbort;
    if (timeoutMs !== void 0) {
      controller = new AbortController();
      timer = setTimeout(abortFromTimer, timeoutMs, controller);
      timer.unref();
      if (requestAbortSignal?.aborted) {
        controller.abort();
      } else if (requestAbortSignal) {
        const timedController = controller;
        onRequestAbort = () => timedController.abort();
        requestAbortSignal.addEventListener("abort", onRequestAbort, { once: true });
      }
    }
    try {
      return await fn(this.connection, controller?.signal ?? requestAbortSignal);
    } catch (e) {
      throw mapPgErrorWithQueryName(e, queryName);
    } finally {
      if (timer !== void 0) {
        clearTimeout(timer);
      }
      if (onRequestAbort) {
        requestAbortSignal?.removeEventListener("abort", onRequestAbort);
      }
      recordDbQueryDuration(queryName, startTime);
    }
  }
  query(db, statement, signal) {
    return executeQuery(db, statement, signal);
  }
  async mutateLifecycleConfiguration(options) {
    if (!this.options.tnx) {
      return this.withTransaction((database) => database.mutateLifecycleConfiguration(options));
    }
    const { bucketId } = options;
    await (0, import_lifecycle.assertLifecycleSchemaReady)(this, bucketId);
    const visible = await this.findBucketById(bucketId, "id,type");
    assertStandardLifecycleBucket(visible);
    const serviceDatabase = this.asSuperUser();
    const locked = await serviceDatabase.findBucketById(bucketId, LIFECYCLE_BUCKET_COLUMNS, {
      forUpdate: true
    });
    const unchanged = options.unchanged(locked);
    const statement = options.write(unchanged ? locked : void 0);
    await this.testLifecycleWritePermission(statement);
    if (unchanged) {
      if (await serviceDatabase.hasMigration("lifecycle-writer-coordination")) {
        await serviceDatabase.runQuery(
          "ReconcileLifecycleState",
          (db, signal) => serviceDatabase.query(
            db,
            {
              text: "SELECT storage.reconcile_lifecycle_state($1, false)",
              values: [bucketId]
            },
            signal
          )
        );
      }
      return locked;
    }
    const result = await serviceDatabase.runQuery(
      options.queryName,
      async (db, signal) => serviceDatabase.query(db, statement, signal)
    );
    const bucket = result.rows[0];
    if (!bucket) throw import_errors.ERRORS.NoSuchBucket(bucketId);
    return bucket;
  }
  async testLifecycleWritePermission(statement) {
    try {
      await this.testPermission(async (database) => {
        const pgDb = database;
        await pgDb.runQuery("TestLifecycleWritePermission", async (db, signal) => {
          const result = await pgDb.query(db, statement, signal);
          if (result.rowCount !== 1)
            throw import_errors.ERRORS.AccessDenied("Bucket lifecycle update not permitted");
        });
      });
    } catch (error) {
      const cause = error instanceof import_errors.StorageBackendError ? error.originalError : error;
      if (!(cause instanceof import_pg.DatabaseError) || cause.code !== "PST01" || cause.schema !== "storage" || cause.table !== "buckets" || cause.constraint !== "protect_bucket_control_update_role") {
        throw error;
      }
    }
  }
  async lockLifecycleObjects(bucketId, objects) {
    if (!this.options.tnx) {
      throw import_errors.ERRORS.InvalidRequest("Lifecycle object locks require a transaction");
    }
    await this.runQuery(
      "SetLifecycleLockTimeout",
      (db, signal) => db.query(
        {
          text: `SELECT set_config('lock_timeout', $1, true) OFFSET 1`,
          values: [`${LIFECYCLE_LOCK_TIMEOUT_MS}ms`]
        },
        { signal }
      )
    );
    try {
      await this.waitObjectLocks(objects.map(({ name }) => ({ bucketId, objectName: name })));
      const bucket = await this.findBucketById(bucketId, LIFECYCLE_BUCKET_COLUMNS, {
        forShare: true
      });
      assertStandardLifecycleBucket(bucket);
      const locked = await this.runQuery(
        "LockLifecycleObjects",
        (db, signal) => this.query(
          db,
          {
            text: `SELECT object_row.id
                   FROM unnest($2::uuid[], $3::text[], $4::text[]) AS target(id, name, version)
                   JOIN storage.objects AS object_row ON object_row.id = target.id
                   WHERE object_row.bucket_id = $1
                     AND (object_row.name, object_row.version)
                         IS NOT DISTINCT FROM (target.name, target.version)
                   ORDER BY object_row.name COLLATE "C", object_row.version COLLATE "C"
                   FOR UPDATE OF object_row`,
            values: [
              bucketId,
              objects.map(({ id }) => id),
              objects.map(({ name }) => name),
              objects.map(({ version }) => version)
            ]
          },
          signal
        )
      );
      return {
        bucket,
        lockedIds: locked.rows.map((row) => row.id)
      };
    } catch (error) {
      if ((0, import_errors.isStorageError)(import_errors.ErrorCode.ResourceLocked, error)) {
        throw import_errors.ERRORS.LockTimeout(error.originalError);
      }
      throw error;
    }
  }
  // Queued and running buckets count toward the limit. Queued buckets have a claim ID but
  // no lease and can be redispatched after redispatchMs. Running buckets set next_run_at
  // when leasing, keeping the count within a bounded index range. Concurrent dispatches
  // can briefly exceed the limit.
  async dispatchDueLifecycleBuckets(input) {
    const { limit, redispatchMs, leaseMs, maxDispatches = limit } = input;
    const result = await this.runQuery(
      "DispatchDueLifecycleBuckets",
      async (db, signal) => this.query(
        db,
        {
          text: `WITH due AS (
                 SELECT state.bucket_id
                 FROM storage.bucket_lifecycle_states AS state
                 JOIN storage.buckets AS bucket ON bucket.id = state.bucket_id
                   AND ${LIFECYCLE_BUCKET_MATCH}
                 WHERE state.next_run_at <= statement_timestamp()
                   AND (state.claim_until IS NULL OR state.claim_until < statement_timestamp())
                 ORDER BY state.next_run_at, state.bucket_id
                 LIMIT GREATEST(0, LEAST($4::integer, $1 - (
                   SELECT count(*) FROM storage.bucket_lifecycle_states AS busy
                   WHERE busy.next_run_at > statement_timestamp() - $3::bigint * interval '1 millisecond'
                     AND busy.next_run_at <= statement_timestamp() + $2::bigint * interval '1 millisecond'
                     AND busy.claim_id IS NOT NULL
                     AND (
                       busy.claim_until >= statement_timestamp()
                       OR (busy.claim_until IS NULL AND busy.next_run_at > statement_timestamp())
                     )
                 )))
                 FOR UPDATE OF state SKIP LOCKED
               )
               UPDATE storage.bucket_lifecycle_states AS state
               SET claim_id = CASE
                     WHEN state.claim_id IS NOT NULL AND state.claim_until IS NULL THEN state.claim_id
                     ELSE gen_random_uuid()
                   END,
                   claim_until = NULL,
                   next_run_at = statement_timestamp() + $2::bigint * interval '1 millisecond',
                   updated_at = clock_timestamp()
               FROM due
               WHERE state.bucket_id = due.bucket_id
               RETURNING state.bucket_id, state.claim_id`,
          values: [limit, redispatchMs, leaseMs, maxDispatches]
        },
        signal
      )
    );
    return result.rows.map((row) => ({ bucketId: row.bucket_id, dispatchId: row.claim_id }));
  }
  async releaseDispatchedLifecycleBuckets(dispatches, signal) {
    if (dispatches.length === 0) return;
    await this.runQuery(
      "ReleaseDispatchedLifecycleBuckets",
      (db, connectionSignal) => this.query(
        db,
        {
          text: `UPDATE storage.bucket_lifecycle_states AS state
                 SET claim_id = NULL,
                     next_run_at = clock_timestamp(),
                     updated_at = clock_timestamp()
                 FROM unnest($1::text[], $2::uuid[]) AS target(bucket_id, claim_id)
                 WHERE state.bucket_id = target.bucket_id
                   AND state.claim_id = target.claim_id
                   AND state.claim_until IS NULL
                   AND state.next_run_at IS NOT NULL`,
          values: [
            dispatches.map(({ bucketId }) => bucketId),
            dispatches.map(({ dispatchId }) => dispatchId)
          ]
        },
        signal && connectionSignal ? AbortSignal.any([signal, connectionSignal]) : signal ?? connectionSignal
      )
    );
  }
  async findLifecycleDispatchState(options) {
    const result = await this.runQuery("FindLifecycleDispatchState", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT MIN(CASE
                     WHEN state.claim_until IS NOT NULL THEN GREATEST(
                       state.next_run_at,
                       LEAST(
                         state.claim_until,
                         CASE
                           WHEN state.last_started_at + $1::bigint * interval '1 millisecond' > statement_timestamp()
                             THEN state.last_started_at + $1::bigint * interval '1 millisecond'
                           ELSE statement_timestamp() + $1::bigint * interval '1 millisecond'
                         END
                       )
                     )
                     -- Dispatched but not yet claimed: revisit when its run would have ended.
                     WHEN state.claim_id IS NOT NULL THEN LEAST(
                       state.next_run_at,
                       statement_timestamp() + $1::bigint * interval '1 millisecond'
                     )
                     ELSE state.next_run_at
                   END) FILTER (WHERE state.next_run_at IS NOT NULL) AS next_dispatch_at,
                   COALESCE(MAX(state.failure_count), 0) AS max_failure_count,
                   (SELECT MIN(attempted_at) FROM storage.lifecycle_abandoned_artifacts)
                     AS oldest_in_flight_started_at,
                   EXISTS (SELECT 1 FROM storage.lifecycle_abandoned_artifacts)
                     AS has_abandoned_artifacts,
                   EXTRACT(EPOCH FROM statement_timestamp() - MAX(state.updated_at)) * 1000
                     AS quiet_ms
            FROM storage.bucket_lifecycle_states AS state
            JOIN storage.buckets AS bucket
              ON bucket.id = state.bucket_id
             AND ${LIFECYCLE_BUCKET_MATCH}
          `,
          values: [options.runBudgetMs]
        },
        signal
      );
    });
    const row = result.rows[0];
    return {
      nextDispatchAt: row.next_dispatch_at,
      maxFailureCount: row.max_failure_count,
      oldestInFlightStartedAt: row.oldest_in_flight_started_at?.toISOString() ?? null,
      hasAbandonedArtifacts: row.has_abandoned_artifacts,
      quietMs: row.quiet_ms === null ? null : Math.max(0, Number(row.quiet_ms))
    };
  }
  async claimLifecycleBucket(input) {
    const result = await this.runQuery("ClaimLifecycleBucket", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            UPDATE storage.bucket_lifecycle_states AS state
            SET claim_id = $2::uuid,
                claim_until = clock_timestamp() + $3::bigint * interval '1 millisecond',
                next_run_at = clock_timestamp(),
                last_started_at = clock_timestamp(),
                updated_at = clock_timestamp()
            FROM storage.buckets AS bucket
            WHERE state.bucket_id = $1
              AND (state.claim_until IS NULL OR state.claim_until < clock_timestamp())
              AND (
                state.next_run_at <= clock_timestamp()
                OR (state.claim_id IS NOT NULL AND state.claim_until IS NULL)
              )
              AND bucket.id = state.bucket_id
              AND ${LIFECYCLE_BUCKET_MATCH}
            RETURNING state.*
          `,
          values: [input.bucketId, input.claimId, input.leaseMs]
        },
        signal
      );
    });
    const row = result.rows[0];
    if (!row) return void 0;
    try {
      return mapLifecycleState(row);
    } catch (error) {
      throw Object.assign(error, { failureCount: row.failure_count });
    }
  }
  async revalidateLifecycleClaim(input) {
    const result = await this.runQuery("RevalidateLifecycleClaim", async (db, signal) => {
      return this.query(
        db,
        {
          text: `
            SELECT state.*
            FROM storage.bucket_lifecycle_states AS state
            JOIN storage.buckets AS bucket
              ON bucket.id = state.bucket_id
             AND ${LIFECYCLE_BUCKET_MATCH}
            WHERE ${LIFECYCLE_CLAIM_IDENTITY}
              AND state.claim_until > clock_timestamp()
          `,
          values: lifecycleClaimIdentityValues(input)
        },
        signal
      );
    });
    return result.rows[0] ? mapLifecycleState(result.rows[0]) : void 0;
  }
  async evaluateNoncurrentLifecyclePage(input) {
    const statement = (0, import_lifecycle2.buildEvaluateNoncurrentLifecyclePageStatement)(input);
    const result = await this.runQuery(
      "EvaluateNoncurrentLifecyclePage",
      (db, signal) => this.query(db, statement, signal)
    );
    const row = result.rows[0];
    if (!row) throw import_errors.ERRORS.InternalError(void 0, "Lifecycle evaluation returned no result");
    return (0, import_lifecycle2.mapLifecycleEvaluationPage)(row, input.pageSize);
  }
  async armLifecycleAttempt(input) {
    if (!this.options.tnx) {
      return this.withTransaction((db) => db.armLifecycleAttempt(input));
    }
    const continuation = (0, import_lifecycle.decodeLifecycleContinuation)(input.continuation);
    const { batch } = input;
    if (batch.versions.length === 0) {
      throw import_errors.ERRORS.InvalidParameter("lifecycle attempt batch");
    }
    if (batch.versions.length > import_schemas.LIFECYCLE_MAX_DELETE_BATCH_SIZE) {
      throw import_errors.ERRORS.InvalidParameter(
        `lifecycle delete batch exceeds ${import_schemas.LIFECYCLE_MAX_DELETE_BATCH_SIZE} versions`
      );
    }
    const serviceDatabase = this.asSuperUser();
    const { bucket, lockedIds } = await serviceDatabase.lockLifecycleObjects(
      input.bucketId,
      batch.versions
    );
    const rules = bucket.lifecycle_configuration === null ? [] : (0, import_lifecycle.compileLifecycleEvaluationRules)(
      bucket.lifecycle_configuration,
      new Date(continuation.snapshotAt)
    );
    const { cutoffs, newerCounts, maximumNewerProbe } = (0, import_lifecycle2.lifecycleRuleParameters)(rules);
    const result = await this.runQuery(
      "ArmLifecycleAttempt",
      (db, signal) => this.query(
        db,
        {
          text: `
            WITH targets AS MATERIALIZED (
              SELECT *
              FROM unnest($13::uuid[], $5::text[], $6::text[], $7::boolean[])
                AS target(id, name, version, is_delete_marker)
            ),
            rules(cutoff_at, newer_noncurrent_versions) AS MATERIALIZED (
              SELECT * FROM unnest($8::timestamptz[], $9::integer[])
            ),
            eligible_targets AS MATERIALIZED (
              SELECT count(*)::integer AS eligible_count
              FROM targets AS target
              JOIN storage.objects AS object_row ON object_row.id = target.id
              WHERE object_row.id = ANY($12::uuid[])
                AND object_row.bucket_id = $1
                AND (object_row.name, object_row.version)
                    IS NOT DISTINCT FROM (target.name, target.version)
                AND object_row.archived_at IS NOT NULL
                AND object_row.is_delete_marker = target.is_delete_marker
                AND object_row.archived_at <= $10::timestamptz
                AND EXISTS (
                  SELECT 1 FROM rules
                  WHERE object_row.archived_at < rules.cutoff_at
                    AND (rules.newer_noncurrent_versions IS NULL OR (
                      SELECT count(*) FROM (
                        SELECT 1 FROM storage.objects AS newer
                        WHERE newer.bucket_id = $1
                          AND newer.name COLLATE "C" = object_row.name COLLATE "C"
                          AND newer.archived_at > object_row.archived_at
                          AND newer.archived_at <= $10::timestamptz
                        ORDER BY newer.archived_at LIMIT $11::integer
                      ) AS bounded_newer
                    ) >= rules.newer_noncurrent_versions)
                )

            )
            UPDATE storage.bucket_lifecycle_states AS state
            SET claim_id = CASE WHEN eligible_targets.eligible_count = cardinality($5::text[])
                                THEN state.claim_id ELSE NULL END,
                claim_until = CASE WHEN eligible_targets.eligible_count = cardinality($5::text[])
                                   THEN clock_timestamp() + $4::bigint * interval '1 millisecond'
                                   ELSE NULL END,
                next_run_at = clock_timestamp(),
                continuation = $14::jsonb,
                updated_at = clock_timestamp()
            FROM storage.buckets AS bucket, eligible_targets
            WHERE ${LIFECYCLE_CLAIM_IDENTITY}
              AND state.claim_until > clock_timestamp()
              AND bucket.id = state.bucket_id
              AND ${LIFECYCLE_BUCKET_MATCH}
              AND bucket.versioning_status <> 'DISABLED'
              AND bucket.lifecycle_configuration_generation = $3::uuid
            RETURNING state.*
          `,
          values: [
            ...lifecycleClaimIdentityValues(input),
            continuation.generation,
            input.leaseMs,
            batch.versions.map((version) => version.name),
            batch.versions.map((version) => version.version),
            batch.versions.map((version) => version.artifacts.length === 0),
            cutoffs,
            newerCounts,
            (0, import_lifecycle2.timestampParameter)(continuation.snapshotAt),
            maximumNewerProbe,
            lockedIds,
            batch.versions.map((version) => version.id),
            JSON.stringify(continuation)
          ]
        },
        signal
      )
    );
    if (!result.rows[0]) return { status: "fenced" };
    if (!result.rows[0].claim_id) return { status: "ineligible" };
    const deleted = await serviceDatabase.runQuery(
      "DeleteLifecycleMetadata",
      (db, signal) => serviceDatabase.query(
        db,
        { text: "SELECT * FROM storage.delete_lifecycle_objects($1::uuid[])", values: [lockedIds] },
        signal
      )
    );
    const deletedIds = new Set(deleted.rows.map((row) => row.id));
    const versions = batch.versions.filter((version) => deletedIds.has(version.id));
    const vetoed = batch.versions.length - versions.length;
    if (vetoed > 0) {
      import_monitoring.logSchema.warning(
        import_monitoring.logger,
        "[LifecycleRule] Kept archived versions whose deletion was vetoed",
        {
          type: "lifecycle-rule",
          tenantId: this.tenantId,
          project: this.tenantId,
          metadata: JSON.stringify({ bucketId: input.bucketId, vetoed })
        }
      );
    }
    const artifacts = versions.flatMap(
      ({ name, version, artifacts: artifacts2 }) => artifacts2.length === 0 ? [] : (0, import_lifecycle.lifecycleArtifactKeys)(name, version).map((key) => ({
        bucketId: input.bucketId,
        key,
        name,
        version
      }))
    );
    const next = (0, import_lifecycle.advanceLifecycleBatch)(
      continuation,
      batch,
      (0, import_counters.lifecycleDeletionCounters)(deleted.rows, {
        tenantId: this.tenantId,
        bucketId: input.bucketId
      })
    );
    const saved = await serviceDatabase.runQuery(
      "SaveLifecycleMetadataDeletions",
      (db, signal) => serviceDatabase.query(
        db,
        {
          text: `WITH outbox AS (
                   INSERT INTO storage.lifecycle_abandoned_artifacts (bucket_id, key, name, version)
                   SELECT $1, artifact.key, artifact.name, artifact.version
                   FROM unnest($5::text[], $6::text[], $7::text[]) AS artifact(key, name, version)
                   ON CONFLICT (bucket_id, key) DO NOTHING
                 )
                 UPDATE storage.bucket_lifecycle_states AS state
                 SET continuation = $3::jsonb,
                     claim_until = clock_timestamp() + $4::bigint * interval '1 millisecond',
                     updated_at = clock_timestamp()
                 WHERE ${LIFECYCLE_CLAIM_IDENTITY}
                 RETURNING state.*`,
          values: [
            ...lifecycleClaimIdentityValues(input),
            JSON.stringify(next),
            input.leaseMs,
            artifacts.map(({ key }) => key),
            artifacts.map(({ name }) => name),
            artifacts.map(({ version }) => version)
          ]
        },
        signal
      )
    );
    if (!saved.rows[0])
      throw new Error("Lifecycle claim disappeared while arming metadata deletions");
    const metadataById = new Map(deleted.rows.map((row) => [row.id, row]));
    return {
      status: "armed",
      state: mapLifecycleState(saved.rows[0]),
      artifacts,
      deleted: versions.map(({ id, name, version }) => ({
        name,
        version,
        isDeleteMarker: metadataById.get(id).is_delete_marker,
        metadata: metadataById.get(id).metadata
      }))
    };
  }
  async listLifecycleAbandonedArtifacts(attemptedBefore, limit) {
    const serviceDatabase = this.asSuperUser();
    const result = await serviceDatabase.runQuery(
      "ListLifecycleAbandonedArtifacts",
      (db, signal) => serviceDatabase.query(
        db,
        {
          text: `
            WITH page AS (
              SELECT bucket_id, key, name, version, attempted_at
              FROM storage.lifecycle_abandoned_artifacts
              WHERE attempted_at < $1::timestamptz
              ORDER BY attempted_at
              LIMIT $2
            ),
            checked AS (
              SELECT page.bucket_id, page.key, page.attempted_at,
                CASE
                  WHEN page.version IS NOT NULL THEN EXISTS (
                    SELECT 1 FROM storage.objects o
                    WHERE o.bucket_id = page.bucket_id
                      AND o.name COLLATE "C" = page.name
                      AND o.version = page.version
                  )
                  ELSE EXISTS (
                    SELECT 1 FROM storage.objects o
                    WHERE o.bucket_id = page.bucket_id
                      AND o.name COLLATE "C" = page.name
                      AND o.version IS NULL
                  )
                END AS live
              FROM page
            ),
            dropped AS (
              DELETE FROM storage.lifecycle_abandoned_artifacts AS artifact
              USING checked
              WHERE checked.live
                AND artifact.bucket_id = checked.bucket_id
                AND artifact.key = checked.key
            )
            SELECT bucket_id, key, live FROM checked ORDER BY attempted_at
          `,
          values: [attemptedBefore, limit]
        },
        signal
      )
    );
    return result.rows.map((row) => ({ bucketId: row.bucket_id, key: row.key, live: row.live }));
  }
  async resolveLifecycleAbandonedArtifacts(deleted, failed) {
    const serviceDatabase = this.asSuperUser();
    await serviceDatabase.runQuery(
      "ResolveLifecycleAbandonedArtifacts",
      (db, signal) => serviceDatabase.query(
        db,
        {
          text: `
            WITH deleted AS (
              DELETE FROM storage.lifecycle_abandoned_artifacts AS artifact
              USING unnest($1::text[], $2::text[]) AS target(bucket_id, key)
              WHERE artifact.bucket_id = target.bucket_id AND artifact.key = target.key
            )
            UPDATE storage.lifecycle_abandoned_artifacts AS artifact
            SET attempted_at = clock_timestamp()
            FROM unnest($3::text[], $4::text[]) AS target(bucket_id, key)
            WHERE artifact.bucket_id = target.bucket_id AND artifact.key = target.key
          `,
          values: [
            deleted.map((artifact) => artifact.bucketId),
            deleted.map((artifact) => artifact.key),
            failed.map((artifact) => artifact.bucketId),
            failed.map((artifact) => artifact.key)
          ]
        },
        signal
      )
    );
  }
  async releaseLifecycleClaim(input) {
    const { continuation } = input;
    if (continuation === void 0 && input.nextRunAt === null) {
      throw import_errors.ERRORS.InvalidParameter("lifecycle release without a schedule");
    }
    const result = await this.runQuery(
      "ReleaseLifecycleClaim",
      (db, signal) => this.query(
        db,
        {
          text: `
            UPDATE storage.bucket_lifecycle_states AS state
            SET continuation = CASE WHEN $6::boolean THEN $3::jsonb ELSE continuation END,
                next_run_at = $4::timestamptz,
                claim_id = NULL,
                claim_until = NULL,
                last_completed_at = clock_timestamp(),
                failure_count = CASE WHEN $5::jsonb IS NOT NULL THEN failure_count + 1 ELSE 0 END,
                last_error = COALESCE($5::jsonb, last_error),
                updated_at = clock_timestamp()
            WHERE ${LIFECYCLE_CLAIM_IDENTITY}
              AND (
                NOT $6::boolean
                OR state.continuation IS NULL
                OR state.continuation @> '{"continuationVersion":1}'::jsonb
              )
          `,
          values: [
            ...lifecycleClaimIdentityValues(input),
            continuation == null ? null : JSON.stringify(continuation),
            input.nextRunAt,
            input.error === void 0 ? null : JSON.stringify(input.error),
            continuation !== void 0
          ]
        },
        signal
      )
    );
    return result.rowCount === 1;
  }
  async completeLifecycleRun(input, lastResult, nextRunAt) {
    if (typeof input.generation !== "string" || !input.generation) {
      throw import_errors.ERRORS.InvalidParameter("lifecycle run generation");
    }
    const result = await this.runQuery(
      "CompleteLifecycleRun",
      (db, signal) => this.query(
        db,
        {
          text: `
            UPDATE storage.bucket_lifecycle_states AS state
            SET continuation = NULL,
                next_run_at = CASE
                  WHEN bucket.lifecycle_configuration_generation = $5::uuid
                    THEN $3::timestamptz
                  ELSE clock_timestamp()
                END,
                claim_id = NULL,
                claim_until = NULL,
                last_completed_at = clock_timestamp(),
                last_success_at = clock_timestamp(),
                last_result = $4::jsonb,
                failure_count = 0,
                last_error = NULL,
                updated_at = clock_timestamp()
            FROM storage.buckets AS bucket
            WHERE ${LIFECYCLE_CLAIM_IDENTITY}
              AND bucket.id = state.bucket_id
              AND (
                state.continuation IS NULL
                OR state.continuation @> '{"continuationVersion":1}'::jsonb
              )
          `,
          values: [
            ...lifecycleClaimIdentityValues(input),
            nextRunAt,
            JSON.stringify(lastResult),
            input.generation
          ]
        },
        signal
      )
    );
    return result.rowCount === 1;
  }
}
function normalizeTimeoutMs(timeoutMs) {
  if (timeoutMs === void 0 || !Number.isFinite(timeoutMs) || timeoutMs <= 0) {
    return void 0;
  }
  return timeoutMs;
}
function abortFromTimer(controller) {
  controller.abort();
}
function normalizeSortOrder(sortOrder) {
  return sortOrder?.toLowerCase() === "desc" ? "DESC" : "ASC";
}
function buildInsert(data) {
  const columns = [];
  const placeholders = [];
  const values = [];
  for (const column in data) {
    if (!Object.prototype.hasOwnProperty.call(data, column)) {
      continue;
    }
    const value = data[column];
    if (value === void 0) {
      continue;
    }
    values.push(value);
    columns.push((0, import_database.quoteIdentifier)(column));
    placeholders.push(`$${values.length}`);
  }
  if (values.length === 0) {
    throw import_errors.ERRORS.NoContentProvided();
  }
  return {
    columns: columns.join(", "),
    placeholders: placeholders.join(", "),
    values
  };
}
function buildUpdate(data) {
  const setClauses = [];
  const values = [];
  for (const column in data) {
    if (!Object.prototype.hasOwnProperty.call(data, column)) {
      continue;
    }
    const value = data[column];
    if (value === void 0) {
      continue;
    }
    values.push(value);
    setClauses.push(`${(0, import_database.quoteIdentifier)(column)} = $${values.length}`);
  }
  if (values.length === 0) {
    throw import_errors.ERRORS.NoContentProvided();
  }
  return {
    setClause: setClauses.join(", "),
    values
  };
}
function buildTupleValues(values) {
  const placeholders = [];
  const queryValues = [];
  for (let index = 0; index < values.length; index++) {
    const { name, version } = values[index];
    placeholders.push(`($${index * 2 + 2}, $${index * 2 + 3})`);
    queryValues.push(name, version);
  }
  return {
    placeholders: placeholders.join(", "),
    values: queryValues
  };
}
function assertStandardLifecycleBucket(bucket) {
  if (bucket.type !== "STANDARD") {
    throw import_errors.ERRORS.LifecycleRequiresStandardBucket();
  }
}
function replacedRowColumns(hasVersioning) {
  const previous = (column) => `(SELECT o.${column} FROM storage.objects o WHERE o.id = storage.objects.id)`;
  return [
    `${previous("id")} AS replaced_id`,
    `${previous("version")} AS replaced_version`,
    `${hasVersioning ? previous("is_delete_marker") : "false"} AS replaced_was_marker`,
    `${previous("metadata")} AS replaced_metadata`
  ].join(", ");
}
function withReplacedRow(row) {
  const { replaced_id, replaced_version, replaced_was_marker, replaced_metadata, ...object } = row;
  if (!replaced_id) {
    return object;
  }
  return {
    ...object,
    replaced: {
      id: replaced_id,
      version: replaced_version,
      isDeleteMarker: replaced_was_marker === true,
      metadata: replaced_metadata
    }
  };
}
function objectLockHash(bucketId, objectName, version) {
  return (0, import_hashing.hashStringToInt)(`${bucketId}/${objectName}${version ? `/${version}` : ""}`);
}
function objectWriteRejected() {
  return import_errors.ERRORS.AccessDenied("Object write was rejected by a database trigger");
}
function assertStoredIdentity(stored, expected) {
  if (stored.bucket_id !== expected.bucket_id || stored.name !== expected.name || expected.version !== void 0 && stored.version !== expected.version) {
    throw objectWriteRejected();
  }
}
function assertPromotedRows(promoted, bucketId, names) {
  for (const row of promoted) {
    if (row.archived_at !== null || row.bucket_id !== bucketId || !names.includes(row.name)) {
      throw objectWriteRejected();
    }
  }
}
function assertObjectWriteCount(actual, expected) {
  if (actual < expected) {
    throw objectWriteRejected();
  }
}
function assertLockedCount(locked, expected) {
  if (locked !== expected) {
    throw import_errors.ERRORS.InternalError(
      void 0,
      `Expected ${expected} advisory locks to be acquired, got ${locked}`
    );
  }
}
function lockClause(filters) {
  if (filters?.forUpdate) {
    return "FOR UPDATE";
  }
  if (filters?.forShare) {
    return "FOR SHARE";
  }
  return "";
}
function objectLockClause(filters) {
  const lock = filters?.forUpdate ? "FOR UPDATE" : filters?.forShare ? "FOR SHARE" : filters?.forKeyShare ? "FOR KEY SHARE" : "";
  if (!lock) {
    return "";
  }
  return filters?.noWait ? `${lock} NOWAIT` : lock;
}
function mapPgError(error, context) {
  if (error instanceof import_pg.DatabaseError) {
    return import_errors2.DBError.fromDBError(error, context);
  }
  return error;
}
function mapPgErrorWithQueryName(error, queryName) {
  return ensurePgErrorQueryName(mapPgError(error), queryName);
}
function ensurePgErrorQueryName(error, queryName) {
  if (!(error instanceof import_errors.StorageBackendError) || !(error.originalError instanceof import_pg.DatabaseError)) {
    return error;
  }
  const metadata = error.metadata;
  if (!metadata) {
    error.metadata = { queryName };
  } else if (metadata.queryName === void 0) {
    metadata.queryName = queryName;
  }
  return error;
}
function isPgLockTimeoutError(error) {
  return error instanceof import_pg.DatabaseError && error.code === "55P03";
}
async function createSavepoint(tnx, savepoint) {
  const query = `SAVEPOINT ${savepoint}`;
  try {
    await tnx.query(query);
  } catch (error) {
    throw (0, import_errors2.mapPgTransactionAbortedError)(error, query);
  }
}
async function rollbackSavepoint(tnx, savepoint) {
  await tnx.query(`ROLLBACK TO SAVEPOINT ${savepoint}`);
  await tnx.query(`RELEASE SAVEPOINT ${savepoint}`);
}
function mapLifecycleState(row) {
  return {
    bucketId: row.bucket_id,
    claimId: row.claim_id,
    continuation: row.continuation === null ? null : (0, import_lifecycle.decodeLifecycleContinuation)(row.continuation),
    failureCount: row.failure_count
  };
}
function lifecycleClaimIdentityValues(input) {
  return [input.bucketId, input.claimId];
}
// Annotate the CommonJS export names for ESM import in node:
0 && (module.exports = {
  S3_KEYS_SCRATCH_TABLE_QUALIFIED_PATTERN,
  StoragePgDB,
  escapeLike
});
//# sourceMappingURL=pg.js.map
