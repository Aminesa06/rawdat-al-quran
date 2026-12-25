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
var object_exports = {};
__export(object_exports, {
  ObjectStorage: () => ObjectStorage
});
module.exports = __toCommonJS(object_exports);
var import_node_crypto = require("node:crypto");
var import_auth = require("../internal/auth/index.js");
var import_database = require("../internal/database/index.js");
var import_errors = require("../internal/errors/index.js");
var import_locator = require("./locator.js");
var import_schemas = require("./schemas/index.js");
var import_database2 = require("./database/index.js");
var import_events = require("./events/index.js");
var import_limits = require("./limits.js");
var import_object_cleanup = require("./object-cleanup.js");
var import_uploader = require("./uploader.js");
var import_content_encoding = require("./validators/content-encoding.js");
const DELETE_NOTIFY_TIMEOUT_MS = 3e4;
function isMissingSourceError(error) {
  if (error instanceof import_errors.StorageBackendError) {
    return error.httpStatusCode === 404;
  }
  return error?.code === "ENOENT";
}
function versionKey(name, version) {
  return `${name}\0${version}`;
}
function toVersionTarget(object) {
  return { name: object.name, version: object.version };
}
function partitionDeleteEntries(entries) {
  const plainNames = [];
  const versionedEntries = [];
  const seenPlainNames = /* @__PURE__ */ new Set();
  const seenVersions = /* @__PURE__ */ new Set();
  for (const entry of entries) {
    if (typeof entry === "string") {
      if (!seenPlainNames.has(entry)) {
        seenPlainNames.add(entry);
        plainNames.push(entry);
      }
    } else {
      const key = versionKey(entry.path, entry.versionId);
      if (!seenVersions.has(key)) {
        seenVersions.add(key);
        versionedEntries.push({ name: entry.path, version: entry.versionId });
      }
    }
  }
  return { plainNames, versionedEntries };
}
class ObjectStorage {
  constructor(backend, db, location, bucketId) {
    this.backend = backend;
    this.db = db;
    this.location = location;
    this.bucketId = bucketId;
    this.uploader = new import_uploader.Uploader(backend, db, location);
  }
  backend;
  db;
  location;
  bucketId;
  uploader;
  /**
   * Runs the RLS checks a move needs against the given (rolled back) database.
   * A versioned move is checked as an INSERT at the destination plus a DELETE
   * of the source, which is what the write path performs; an unversioned move
   * is checked as the in-place UPDATE it performs.
   */
  async authorizeMove(db, move, sourceObject, statuses, isVersionedMove, metadata = sourceObject.metadata, userMetadata = sourceObject.user_metadata) {
    if (!isVersionedMove) {
      return db.updateObject(
        this.bucketId,
        move.sourceObjectName,
        {
          name: move.destinationObjectName,
          version: move.newVersion,
          bucket_id: move.destinationBucket,
          owner: move.owner
        },
        sourceObject.version ?? void 0
      );
    }
    const { deleted: authorizedDelete } = await db.deleteObject(
      this.bucketId,
      move.sourceObjectName,
      sourceObject.version,
      { skipPromotion: true, versioningStatus: statuses.source, owner: move.owner }
    );
    if (!authorizedDelete) {
      const stillThere = await db.asSuperUser().findObject(
        this.bucketId,
        move.sourceObjectName,
        "id",
        { dontErrorOnEmpty: true },
        sourceObject.version ?? null
      );
      if (!stillThere) {
        throw import_errors.ERRORS.NoSuchKey(move.sourceObjectName);
      }
      throw import_errors.ERRORS.AccessDenied("Access denied");
    }
    await db.upsertObject(
      {
        bucket_id: move.destinationBucket,
        name: move.destinationObjectName,
        owner: move.owner,
        metadata,
        user_metadata: userMetadata,
        version: move.newVersion
      },
      { versioningStatus: statuses.destination, currentVersion: true }
    );
    return authorizedDelete;
  }
  /**
   * Reads a bucket's versioning status under its shared lock, so the writes
   * that follow in the same transaction can pass it as a hint and a status
   * transition waits for them. Buckets on a schema without versioning are
   * DISABLED.
   */
  async lockVersioningStatus(superUserDb, bucketId) {
    if (!await superUserDb.hasMigration("object-versioning-core")) {
      return "DISABLED";
    }
    const bucket = await superUserDb.findBucketById(bucketId, "versioning_status", {
      forShare: true
    });
    return bucket.versioning_status ?? "DISABLED";
  }
  /**
   * Copies the source bytes to a new version. The source row is read without
   * a lock, so a concurrent hard delete or in-place overwrite can remove those
   * bytes first: the row is resolved again and the copy retried once against
   * the row it points at now (the callback receives that row, so the retry
   * works from its version and metadata); a source that is gone is reported
   * as missing.
   */
  async copySourceContent(params) {
    try {
      return { result: await params.copy(params.source), source: params.source };
    } catch (error) {
      if (!isMissingSourceError(error)) {
        throw error;
      }
      const current = await params.resolveSource();
      if (!current || current.version === params.source.version) {
        throw import_errors.ERRORS.NoSuchKey(params.sourceKey, error);
      }
      try {
        return { result: await params.copy(current), source: current };
      } catch (retryError) {
        if (isMissingSourceError(retryError)) {
          throw import_errors.ERRORS.NoSuchKey(params.sourceKey, retryError);
        }
        throw retryError;
      }
    }
  }
  /**
   * Reads the versioning status of the move's buckets in one statement.
   * With forShare the rows stay share-locked for the rest of the transaction,
   * so a status transition waits for the move and the writes can reuse the
   * status instead of locking again.
   */
  async readMoveVersioningStatuses(superUserDb, destinationBucket, filters) {
    const buckets = await superUserDb.findBucketsById(
      [this.bucketId, destinationBucket],
      "id,versioning_status",
      filters
    );
    const statusOf = (bucketId) => buckets.find((bucket) => bucket.id === bucketId)?.versioning_status ?? "DISABLED";
    return { source: statusOf(this.bucketId), destination: statusOf(destinationBucket) };
  }
  /**
   * Impersonate any subsequent chained operations
   * as superUser bypassing RLS rules
   */
  asSuperUser() {
    return new ObjectStorage(this.backend, this.db.asSuperUser(), this.location, this.bucketId);
  }
  async uploadFromRequest(request, file) {
    const bucket = await this.db.asSuperUser().findBucketById(this.bucketId, "id, file_size_limit, allowed_mime_types");
    const uploadRequest = await (0, import_uploader.fileUploadFromRequest)(request, {
      objectName: file.objectName,
      fileSizeLimit: bucket.file_size_limit,
      allowedMimeTypes: bucket.allowed_mime_types || [],
      bodyProxy: "limit"
    });
    return this.uploadNewObject({
      file: uploadRequest,
      objectName: file.objectName,
      owner: file.owner,
      isUpsert: Boolean(file.isUpsert),
      signal: file.signal,
      userMetadata: uploadRequest.userMetadata
    });
  }
  /**
   * Upload a new object to a storage
   * @param request
   */
  async uploadNewObject(request) {
    (0, import_limits.mustBeValidKey)(request.objectName);
    const path = `${this.bucketId}/${request.objectName}`;
    const { metadata, obj } = await this.uploader.upload({
      ...request,
      bucketId: this.bucketId,
      uploadType: "standard"
    });
    return { objectMetadata: metadata, path, id: obj.id, version: obj.version };
  }
  /**
   * Deletes an object from the remote storage
   * and the database
   * @param objectName
   * @param versionId
   */
  async deleteObject(objectName, versionId, options = {}) {
    const { eventObject, freed, isMarkerWrite, promoted, wasNoncurrent, committedAt } = await this.db.withTransaction(
      (db) => db.asSuperUser().withTransaction(async (superUserDb) => {
        const { obj, versioningStatus } = await this.lockObjectForDelete(
          superUserDb,
          objectName,
          versionId
        );
        const authorized = await db.testPermission(async (permissionDb) => {
          if (obj || versioningStatus === "DISABLED") {
            try {
              const probeResult = this.bucketId === "reports" ? {
                deleted: (await permissionDb.authorizeReportDeleteCandidates(
                  this.bucketId,
                  [objectName],
                  [obj?.version ?? ""]
                )).map((candidate) => ({
                  name: candidate.object_name,
                  version: candidate.object_version
                }))[0],
                promoted: void 0
              } : await permissionDb.deleteObject(
                this.bucketId,
                objectName,
                obj?.version,
                {
                  skipPromotion: true,
                  versioningStatus,
                  owner: options.owner
                }
              );
              return probeResult?.deleted;
            } catch (error) {
              throw error;
            }
          }
          const { deleted: candidate } = await permissionDb.asSuperUser().deleteObject(this.bucketId, objectName, void 0, {
            versioningStatus,
            owner: options.owner
          });
          if (!candidate) {
            return void 0;
          }
          const { deleted: deletable } = await permissionDb.deleteObjectVersions(
            this.bucketId,
            [{ name: objectName, version: candidate.version }],
            { skipPromotion: true }
          );
          return deletable.length > 0 ? candidate : void 0;
        });
        if (!authorized) {
          if (!obj) {
            throw import_errors.ERRORS.NoSuchKey(objectName);
          }
          throw import_errors.ERRORS.AccessDenied("Access denied");
        }
        const { deleted, promoted: promoted2 } = await superUserDb.deleteObject(
          this.bucketId,
          objectName,
          versionId,
          {
            versioningStatus,
            owner: options.owner
          }
        );
        if (!deleted) {
          throw import_errors.ERRORS.AccessDenied("Access denied");
        }
        const isMarkerWrite2 = deleted.is_delete_marker && deleted.version !== obj?.version;
        const freed2 = isMarkerWrite2 ? (0, import_database2.replacedContent)(deleted) : obj;
        return {
          eventObject: obj ?? deleted,
          freed: freed2,
          isMarkerWrite: isMarkerWrite2,
          promoted: promoted2,
          wasNoncurrent: (0, import_database2.wasNoncurrentVersion)(deleted),
          committedAt: Date.now()
        };
      })
    );
    try {
      if (freed) {
        await this.deleteFreedContent([{ name: objectName, version: freed.version }]);
      }
    } finally {
      await Promise.allSettled([
        import_events.ObjectRemoved.notify(
          {
            tenant: this.db.tenant(),
            name: objectName,
            version: eventObject.version ?? null,
            bucketId: this.bucketId,
            reqId: this.db.reqId,
            sbReqId: this.db.sbReqId,
            metadata: eventObject.metadata,
            bytesChanged: -(0, import_schemas.metadataSize)(freed?.metadata) || 0,
            objectsChanged: -(0, import_schemas.objectsFreed)(freed) || 0,
            // A marker's bytes are freed from the null-version row its insert
            // reused in place, which can differ from eventObject when the key has
            // prior history under both SUSPENDED and ENABLED versioning.
            ...(0, import_events.replacedObjectField)(isMarkerWrite ? freed : void 0)
          },
          committedAt,
          { purgeCache: true, purgeCacheVersionId: wasNoncurrent ? versionId : void 0 }
        ),
        // An older row silently became current for this key.
        // No bytes changed, but this should be logged and CDN must be invalidated
        ...promoted ? [
          import_events.ObjectPromoted.notify(
            {
              tenant: this.db.tenant(),
              name: objectName,
              bucketId: this.bucketId,
              reqId: this.db.reqId,
              sbReqId: this.db.sbReqId,
              version: promoted.version ?? null,
              metadata: promoted.metadata,
              bytesChanged: 0,
              objectsChanged: 0
            },
            // +1 to ensure this event is applied after the remove above
            committedAt + 1,
            { purgeCache: true }
          )
        ] : []
      ]);
    }
  }
  deleteFreedContent(objects) {
    return (0, import_object_cleanup.deleteObjectContent)(
      {
        tenant: this.db.tenant(),
        bucketId: this.bucketId,
        objects,
        reqId: this.db.reqId,
        sbReqId: this.db.sbReqId
      },
      () => {
        const keys = (0, import_locator.getObjectDeletionKeys)(this.location, {
          tenantId: this.db.tenantId,
          bucketId: this.bucketId,
          objects
        });
        return (0, import_object_cleanup.deleteBackendObjects)(this.backend, this.location.getRootLocation(), keys);
      }
    );
  }
  /**
   * Takes the advisory lock a delete needs and reads the row it acts on.
   *
   * Deleting the current row (no versionId, or the versionId of the current
   * version) locks the key: writing a delete marker or promoting the next
   * version changes what is current, and every writer serializes on that
   * lock. Deleting a non-current version locks only that version, since
   * nothing the current row depends on changes and other writes to the key
   * can proceed. The lock scope is decided from an unlocked read and
   * verified once the row is locked.
   */
  async lockObjectForDelete(superUserDb, objectName, versionId) {
    const lockAndRead = async (lockVersion) => {
      await superUserDb.waitObjectLock(this.bucketId, objectName, lockVersion, { timeout: 5e3 });
      const versioningStatus = await this.lockVersioningStatus(superUserDb, this.bucketId);
      const obj = await superUserDb.findObject(
        this.bucketId,
        objectName,
        "id,version,metadata,is_delete_marker,is_versioned,archived_at",
        { forUpdate: true, dontErrorOnEmpty: true },
        versionId
      );
      return { obj, versioningStatus };
    };
    if (versionId === void 0) {
      const locked2 = await lockAndRead();
      if (!locked2.obj && !(0, import_limits.isValidKey)(objectName)) {
        throw import_errors.ERRORS.NoSuchKey(objectName);
      }
      return locked2;
    }
    const peeked = await superUserDb.findObject(
      this.bucketId,
      objectName,
      "archived_at",
      { dontErrorOnEmpty: true },
      versionId
    );
    if (!peeked) {
      throw import_errors.ERRORS.NoSuchKey(objectName);
    }
    const isCurrent = !peeked.archived_at;
    const locked = await lockAndRead(isCurrent ? void 0 : versionId);
    if (!locked.obj) {
      throw import_errors.ERRORS.NoSuchKey(objectName);
    }
    if (!locked.obj.archived_at !== isCurrent) {
      throw import_errors.ERRORS.ResourceLocked(
        new Error("Object version changed state while acquiring its lock")
      );
    }
    return locked;
  }
  /**
   * Deletes multiple objects from the remote storage
   * and the database. Each entry is either a bare path (delete whichever
   * row is currently at that path) or a {path, versionId} pair (delete that
   * exact version only).
   *
   * Each batch takes its locks in the same order as uploads and moves:
   * advisory locks on every key, then the bucket's shared status lock, then
   * row locks on the targeted rows.
   * @param entries
   */
  async deleteObjects(entries, options = {}) {
    const results = [];
    for (let i = 0; i < entries.length; i += import_limits.MAX_OBJECTS_PER_DELETE_BATCH) {
      const targets = partitionDeleteEntries(entries.slice(i, i + import_limits.MAX_OBJECTS_PER_DELETE_BATCH));
      const { locked, applied, committedAt } = await this.db.withTransaction(
        (db) => db.asSuperUser().withTransaction(async (superUserDb) => {
          const locked2 = await this.lockDeleteTargets(superUserDb, targets);
          const authorized = await this.authorizeDeleteTargets(db, locked2, options);
          const applied2 = await this.applyDeleteTargets(superUserDb, locked2, authorized, options);
          return { locked: locked2, applied: applied2, committedAt: Date.now() };
        })
      );
      await this.cleanupDeletedObjects(locked, applied, committedAt);
      results.push(...applied.plain, ...applied.versioned);
    }
    return results;
  }
  /**
   * Locks every targeted key and reads the rows the batch will act on: the
   * current row of each plain name and the exact row of each version entry.
   */
  async lockDeleteTargets(superUserDb, targets) {
    const names = [
      .../* @__PURE__ */ new Set([...targets.plainNames, ...targets.versionedEntries.map((entry) => entry.name)])
    ];
    await superUserDb.waitObjectLocks(
      names.map((objectName) => ({ bucketId: this.bucketId, objectName })),
      { timeout: 5e3 }
    );
    const bucket = await superUserDb.hasMigration("object-versioning-core") ? await superUserDb.findBucketById(this.bucketId, "id,versioning_status", {
      forShare: true,
      dontErrorOnEmpty: true
    }) : void 0;
    const versioningStatus = bucket?.versioning_status ?? "DISABLED";
    const rows = await superUserDb.findObjectTargets(
      this.bucketId,
      { names: targets.plainNames, versions: targets.versionedEntries },
      "name,version,metadata,is_delete_marker,is_versioned,archived_at",
      { forUpdate: true }
    );
    const plainNames = new Set(targets.plainNames);
    const versionKeys = new Set(
      targets.versionedEntries.map((entry) => versionKey(entry.name, entry.version))
    );
    const plainObjects = /* @__PURE__ */ new Map();
    const versionedObjects = [];
    for (const row of rows) {
      if (!row.archived_at && plainNames.has(row.name)) {
        plainObjects.set(row.name, row);
      }
      if (row.version && versionKeys.has(versionKey(row.name, row.version))) {
        versionedObjects.push(row);
      }
    }
    return {
      targets,
      versioningStatus,
      plainObjects,
      versionedObjects,
      missingPlainNames: targets.plainNames.filter(
        (name) => !plainObjects.has(name) && (0, import_limits.isValidKey)(name)
      )
    };
  }
  /**
   * Runs the RLS permission probes for the locked targets and returns the
   * subset the caller may delete.
   */
  async authorizeDeleteTargets(db, locked, options) {
    const { versioningStatus } = locked;
    const existingPlainNames = [...locked.plainObjects.keys()];
    const authorizedPlainObjects = existingPlainNames.length > 0 ? await db.testPermission(
      (permissionDb) => this.bucketId === "reports" ? permissionDb.authorizeReportDeleteCandidates(
        this.bucketId,
        existingPlainNames,
        existingPlainNames.map((name) => locked.plainObjects.get(name).version)
      ) : permissionDb.deleteObjects(this.bucketId, existingPlainNames, "name", {
        skipDeleteMarkers: true
      })
    ) : [];
    const authorizedPlainNames = new Set(authorizedPlainObjects.map((object) => this.bucketId === "reports" ? object.object_name : object.name));
    if (versioningStatus !== "DISABLED" && locked.missingPlainNames.length > 0) {
      for (const name of await this.authorizeDeleteMarkers(
        db,
        locked.missingPlainNames,
        versioningStatus,
        options
      )) {
        authorizedPlainNames.add(name);
      }
    }
    const authorizedVersionedProbe = locked.versionedObjects.length > 0 ? await db.testPermission(
      (permissionDb) => this.bucketId === "reports" ? permissionDb.authorizeReportDeleteCandidates(
        this.bucketId,
        locked.versionedObjects.map((object) => object.name),
        locked.versionedObjects.map((object) => object.version)
      ) : permissionDb.deleteObjectVersions(
        this.bucketId,
        locked.versionedObjects.map(toVersionTarget),
        { skipPromotion: true }
      )
    ) : void 0;
    const authorizedVersionedObjects = this.bucketId === "reports" ? (authorizedVersionedProbe ?? []).map((object) => ({
      name: object.object_name,
      version: object.object_version
    })) : authorizedVersionedProbe?.deleted ?? [];
    return {
      plainNames: locked.targets.plainNames.filter((name) => authorizedPlainNames.has(name)),
      versioned: authorizedVersionedObjects.map(toVersionTarget)
    };
  }
  /**
   * Deleting a missing key on a versioned bucket still writes a delete marker
   * (S3 parity), and the caller must hold DELETE permission over the key —
   * the same policy that governs every other delete. A DELETE policy only
   * evaluates against rows, so the probe materializes the markers as
   * superuser inside the rolled-back transaction and asks, in one filtered
   * statement, which of them the caller may delete: per-name verdicts in a
   * constant number of statements, and no INSERT policy involved.
   */
  async authorizeDeleteMarkers(db, names, versioningStatus, options) {
    return db.testPermission(async (permissionDb) => {
      const candidates = await permissionDb.asSuperUser().deleteObjects(this.bucketId, names, "name", { versioningStatus, owner: options.owner });
      const { deleted: deletable } = await permissionDb.deleteObjectVersions(
        this.bucketId,
        candidates.map((marker) => ({ name: marker.name, version: marker.version })),
        { skipPromotion: true }
      );
      return deletable.map((marker) => marker.name);
    });
  }
  async applyDeleteTargets(superUserDb, locked, authorized, options) {
    const plain = authorized.plainNames.length > 0 ? await superUserDb.deleteObjects(this.bucketId, authorized.plainNames, "name", {
      versioningStatus: locked.versioningStatus,
      owner: options.owner
    }) : [];
    const { deleted: versioned, promoted } = authorized.versioned.length > 0 ? await superUserDb.deleteObjectVersions(this.bucketId, authorized.versioned) : { deleted: [], promoted: [] };
    return { plain, versioned, promoted };
  }
  /**
   * Removes the backend content that nothing preserves any more and emits the
   * removal webhooks after commit. A delete marker hides the row that was current before
   * it, so that row is what gets reported and, unless versioning preserves
   * it, physically removed.
   */
  async cleanupDeletedObjects(locked, applied, committedAt) {
    if (applied.plain.length === 0 && applied.versioned.length === 0) {
      return;
    }
    const priorPlainObject = (deleted) => deleted.is_delete_marker ? locked.plainObjects.get(deleted.name) : void 0;
    const removalEvents = [
      ...applied.plain.map((deleted) => {
        if (!deleted.is_delete_marker) {
          return {
            object: deleted,
            bytesChanged: -(0, import_schemas.metadataSize)(deleted.metadata) || 0,
            objectsChanged: -(0, import_schemas.objectsFreed)(deleted) || 0,
            purgeCacheVersionId: void 0
          };
        }
        const replaced = (0, import_database2.replacedContent)(deleted);
        return {
          object: priorPlainObject(deleted) ?? deleted,
          bytesChanged: -(0, import_schemas.metadataSize)(replaced?.metadata) || 0,
          objectsChanged: -(0, import_schemas.objectsFreed)(replaced) || 0,
          purgeCacheVersionId: void 0,
          ...(0, import_events.replacedObjectField)(replaced)
        };
      }),
      ...applied.versioned.map((deleted) => ({
        object: deleted,
        bytesChanged: -(0, import_schemas.metadataSize)(deleted.metadata) || 0,
        objectsChanged: -(0, import_schemas.objectsFreed)(deleted) || 0,
        // `applied.versioned` entries are deletes of a caller-named exact
        // version, which can still have been the current row
        // only narrow the purge when the row removed was confirmed already noncurrent.
        purgeCacheVersionId: (0, import_database2.wasNoncurrentVersion)(deleted) ? deleted.version : void 0
      }))
    ];
    const freedContent = [];
    for (const deleted of applied.plain) {
      if (!deleted.is_delete_marker) {
        freedContent.push({ name: deleted.name, version: deleted.version });
        continue;
      }
      const replaced = (0, import_database2.replacedContent)(deleted);
      if (replaced) {
        freedContent.push({ name: deleted.name, version: replaced.version });
      }
    }
    for (const deleted of applied.versioned) {
      freedContent.push({ name: deleted.name, version: deleted.version });
    }
    try {
      await this.deleteFreedContent(freedContent);
    } finally {
      const notifySignal = AbortSignal.timeout(DELETE_NOTIFY_TIMEOUT_MS);
      await Promise.allSettled([
        import_events.ObjectRemoved.notifyBatch(
          removalEvents.map((event) => ({
            payload: {
              tenant: this.db.tenant(),
              name: event.object.name,
              bucketId: this.bucketId,
              reqId: this.db.reqId,
              sbReqId: this.db.sbReqId,
              version: event.object.version ?? null,
              metadata: event.object.metadata,
              bytesChanged: event.bytesChanged,
              objectsChanged: event.objectsChanged,
              ..."replacedObject" in event && event.replacedObject ? { replacedObject: event.replacedObject } : {}
            },
            applyTime: committedAt,
            purgeCacheVersionId: event.purgeCacheVersionId
          })),
          { purgeCache: true, signal: notifySignal }
        ),
        // An older row silently became current for each of these keys.
        // No bytes changed, but this should be logged and CDN must be invalidated.
        import_events.ObjectPromoted.notifyBatch(
          applied.promoted.map((object) => ({
            payload: {
              tenant: this.db.tenant(),
              name: object.name,
              bucketId: this.bucketId,
              reqId: this.db.reqId,
              sbReqId: this.db.sbReqId,
              version: object.version ?? null,
              metadata: object.metadata,
              bytesChanged: 0,
              objectsChanged: 0
            },
            // +1 to ensure this event is applied after the remove above
            applyTime: committedAt + 1
          })),
          { purgeCache: true, signal: notifySignal }
        )
      ]);
    }
  }
  /**
   * Updates the owner of an object in the database
   * @param objectName
   * @param owner
   */
  updateObjectOwner(objectName, owner) {
    return this.db.updateObjectOwner(this.bucketId, objectName, owner);
  }
  /**
   * Finds an object by name, optionally pinned to a specific version id
   * @param objectName
   * @param columns
   * @param filters
   * @param version
   */
  async findObject(objectName, columns = "id", filters, version) {
    (0, import_limits.mustBeValidKey)(objectName);
    return this.db.findObject(
      this.bucketId,
      objectName,
      columns,
      { ...filters, excludeDeleteMarkers: true },
      version
    );
  }
  /**
   * Find multiple objects by name
   * @param objectNames
   * @param columns
   */
  async findObjects(objectNames, columns = "id") {
    return this.db.findObjects(this.bucketId, objectNames, columns, {
      excludeDeleteMarkers: true
    });
  }
  /**
   * Copies an existing remote object to a given location
   * @param sourceKey
   * @param destinationBucket
   * @param destinationKey
   * @param owner
   * @param conditions
   * @param copyMetadata
   * @param preserveUnspecifiedFileMetadata
   * @param upsert
   * @param fileMetadata
   * @param userMetadata
   */
  async copyObject({
    sourceKey,
    sourceVersionId,
    destinationBucket,
    destinationKey,
    owner,
    conditions,
    copyMetadata = true,
    preserveUnspecifiedFileMetadata,
    upsert,
    uploadType,
    metadata: fileMetadata,
    userMetadata
  }) {
    (0, import_limits.mustBeValidKey)(destinationKey);
    const newVersion = (0, import_node_crypto.randomUUID)();
    const s3SourceKey = this.location.getKeyLocation({
      tenantId: this.db.tenantId,
      bucketId: this.bucketId,
      objectName: sourceKey
    });
    const s3DestinationKey = this.location.getKeyLocation({
      tenantId: this.db.tenantId,
      bucketId: destinationBucket,
      objectName: destinationKey
    });
    const originObject = await this.findObject(
      sourceKey,
      "bucket_id,metadata,user_metadata,version",
      void 0,
      sourceVersionId
    );
    const deriveDestination = (source) => {
      const destinationMetadata2 = { ...source.metadata || {} };
      if (!copyMetadata) {
        if (!preserveUnspecifiedFileMetadata) {
          delete destinationMetadata2.cacheControl;
          delete destinationMetadata2.contentEncoding;
          delete destinationMetadata2.mimetype;
        }
        if (fileMetadata?.cacheControl !== void 0) {
          destinationMetadata2.cacheControl = fileMetadata.cacheControl;
        }
        if (fileMetadata?.mimetype !== void 0) {
          destinationMetadata2.mimetype = fileMetadata.mimetype;
        }
        if (fileMetadata?.contentEncoding !== void 0) {
          destinationMetadata2.contentEncoding = (0, import_content_encoding.validateContentEncoding)(
            fileMetadata.contentEncoding
          );
        }
      }
      return {
        destinationMetadata: destinationMetadata2,
        destinationUserMetadata: copyMetadata ? source.user_metadata : userMetadata
      };
    };
    let { destinationMetadata, destinationUserMetadata } = deriveDestination(originObject);
    await this.uploader.canUpload({
      bucketId: destinationBucket,
      objectName: destinationKey,
      owner,
      isUpsert: upsert,
      userMetadata: destinationUserMetadata || void 0,
      metadata: destinationMetadata
    });
    try {
      const { result: copyResult } = await this.copySourceContent({
        source: originObject,
        sourceKey,
        resolveSource: () => this.db.findObject(
          this.bucketId,
          sourceKey,
          "bucket_id,metadata,user_metadata,version",
          { dontErrorOnEmpty: true, excludeDeleteMarkers: true },
          sourceVersionId
        ),
        copy: (source) => {
          ;
          ({ destinationMetadata, destinationUserMetadata } = deriveDestination(source));
          return this.backend.copyObject(
            this.location.getRootLocation(),
            s3SourceKey,
            source.version,
            s3DestinationKey,
            newVersion,
            destinationMetadata,
            conditions,
            { copyMetadata }
          );
        }
      });
      const metadata = await this.backend.headObject(
        this.location.getRootLocation(),
        s3DestinationKey,
        newVersion
      );
      const {
        object: destinationObject,
        committedAt,
        wasOverwrite
      } = await this.db.asSuperUser().withTransaction(async (db) => {
        await db.waitObjectLock(destinationBucket, destinationKey, void 0, {
          timeout: 3e3
        });
        const versioningStatus = await this.lockVersioningStatus(db, destinationBucket);
        const existingDestObject = await db.findObject(
          destinationBucket,
          destinationKey,
          "id,name,metadata,version,bucket_id,is_delete_marker,is_versioned",
          {
            dontErrorOnEmpty: true,
            forUpdate: true
          }
        );
        if (!upsert && existingDestObject && !existingDestObject.is_delete_marker) {
          throw import_errors.ERRORS.KeyAlreadyExists(destinationKey);
        }
        await this.uploader.authorizeUpload(db.asCaller(), {
          bucketId: destinationBucket,
          objectName: destinationKey,
          owner,
          isUpsert: upsert,
          userMetadata: destinationUserMetadata ?? void 0,
          metadata: destinationMetadata,
          currentObjectIsDeleteMarker: existingDestObject?.is_delete_marker === true
        });
        const object = await db.upsertObject(
          {
            bucket_id: destinationBucket,
            name: destinationKey,
            owner,
            metadata: {
              ...destinationMetadata,
              lastModified: copyResult.lastModified,
              eTag: copyResult.eTag
            },
            user_metadata: destinationUserMetadata,
            version: newVersion
          },
          { versioningStatus }
        );
        return {
          object,
          committedAt: Date.now(),
          // ENABLED versioning archives the destination's prior current row
          // instead of replacing it in place, so replacedContent() below
          // never sees it - check what the destination key pointed to
          // before this write instead of what got physically overwritten.
          wasOverwrite: Boolean(existingDestObject && !existingDestObject.is_delete_marker)
        };
      });
      const replaced = (0, import_database2.replacedContent)(destinationObject);
      if (replaced) {
        await import_events.ObjectAdminDelete.send({
          name: destinationKey,
          bucketId: destinationBucket,
          tenant: this.db.tenant(),
          version: replaced.version ?? void 0,
          reqId: this.db.reqId,
          sbReqId: this.db.sbReqId
        }).catch(() => void 0);
      }
      await import_events.ObjectCreatedCopyEvent.notify(
        {
          tenant: this.db.tenant(),
          name: destinationKey,
          version: newVersion,
          bucketId: destinationBucket,
          metadata,
          uploadType,
          bytesChanged: (0, import_schemas.metadataSize)(metadata) - (0, import_schemas.metadataSize)(replaced?.metadata),
          objectsChanged: 1 - (0, import_schemas.objectsFreed)(replaced),
          ...(0, import_events.replacedObjectField)(replaced),
          reqId: this.db.reqId,
          sbReqId: this.db.sbReqId
        },
        committedAt,
        { purgeCache: wasOverwrite || Boolean(replaced) }
      );
      return {
        destObject: destinationObject,
        httpStatusCode: copyResult.httpStatusCode,
        eTag: copyResult.eTag,
        lastModified: copyResult.lastModified
      };
    } catch (e) {
      if (!await (0, import_uploader.isCommittedVersion)(this.db, destinationBucket, destinationKey, newVersion)) {
        await (0, import_uploader.cleanupUncommittedObject)(this.db, destinationBucket, destinationKey, newVersion);
      }
      throw e;
    }
  }
  /**
   * Moves an existing remote object to a given location
   * @param sourceObjectName
   * @param destinationBucket
   * @param destinationObjectName
   * @param owner
   */
  async moveObject(sourceObjectName, destinationBucket, destinationObjectName, uploadType, owner, sourceVersionId) {
    (0, import_limits.mustBeValidKey)(destinationObjectName);
    const move = {
      sourceObjectName,
      destinationBucket,
      destinationObjectName,
      newVersion: (0, import_node_crypto.randomUUID)(),
      owner
    };
    const s3SourceKey = this.location.getKeyLocation({
      tenantId: this.db.tenantId,
      bucketId: this.bucketId,
      objectName: sourceObjectName
    });
    const s3DestinationKey = this.location.getKeyLocation({
      tenantId: this.db.tenantId,
      bucketId: destinationBucket,
      objectName: destinationObjectName
    });
    const isSamePath = this.bucketId === destinationBucket && sourceObjectName === destinationObjectName;
    const isSamePathNoop = isSamePath && sourceVersionId === void 0;
    const objectKeys = [
      { bucketId: this.bucketId, objectName: sourceObjectName },
      { bucketId: destinationBucket, objectName: destinationObjectName }
    ];
    const { statuses, sourceForPermCheck } = await this.db.testPermission(async (db) => {
      await db.waitObjectLocks(objectKeys, { timeout: 5e3 });
      const superUserDb = db.asSuperUser();
      const statuses2 = await this.readMoveVersioningStatuses(superUserDb, destinationBucket, {
        forShare: false
      });
      const isVersionedMove = statuses2.source !== "DISABLED" || statuses2.destination !== "DISABLED";
      const needsSourceMetadata = isVersionedMove || isSamePathNoop;
      const sourceForPermCheck2 = await db.findObject(
        this.bucketId,
        sourceObjectName,
        needsSourceMetadata ? "id, version, metadata, user_metadata" : "id, version",
        { excludeDeleteMarkers: true },
        sourceVersionId
      );
      const destinationForPermCheck = await superUserDb.findObject(
        destinationBucket,
        destinationObjectName,
        "is_delete_marker",
        { dontErrorOnEmpty: true }
      );
      if (destinationForPermCheck && !destinationForPermCheck.is_delete_marker && !isSamePath) {
        throw import_errors.ERRORS.KeyAlreadyExists(destinationObjectName);
      }
      await this.authorizeMove(
        db,
        move,
        sourceForPermCheck2,
        statuses2,
        isVersionedMove && !isSamePathNoop
      );
      return { statuses: statuses2, sourceForPermCheck: sourceForPermCheck2 };
    });
    if (isSamePathNoop) {
      return {
        destObject: {
          ...sourceForPermCheck,
          name: sourceObjectName,
          bucket_id: this.bucketId
        }
      };
    }
    let sourceObj = await this.db.asSuperUser().findObject(
      this.bucketId,
      sourceObjectName,
      "id, version,user_metadata",
      { excludeDeleteMarkers: true },
      sourceVersionId
    );
    try {
      const copied = await this.copySourceContent({
        source: sourceObj,
        sourceKey: sourceObjectName,
        resolveSource: () => this.db.asSuperUser().findObject(
          this.bucketId,
          sourceObjectName,
          "id, version,user_metadata",
          { dontErrorOnEmpty: true, excludeDeleteMarkers: true },
          sourceVersionId
        ),
        copy: (source) => this.backend.copyObject(
          this.location.getRootLocation(),
          s3SourceKey,
          source.version,
          s3DestinationKey,
          move.newVersion
        )
      });
      sourceObj = copied.source;
      const metadata = await this.backend.headObject(
        this.location.getRootLocation(),
        s3DestinationKey,
        move.newVersion
      );
      const moved = await this.db.asSuperUser().withTransaction(async (superUserDb) => {
        await superUserDb.waitObjectLocks(objectKeys, { timeout: 5e3 });
        const lockedStatuses = await this.readMoveVersioningStatuses(
          superUserDb,
          destinationBucket,
          { forShare: true }
        );
        const lockedVersionedMove = lockedStatuses.source !== "DISABLED" || lockedStatuses.destination !== "DISABLED";
        if (lockedStatuses.source !== statuses.source || lockedStatuses.destination !== statuses.destination) {
          throw import_errors.ERRORS.ResourceLocked(
            new Error("Bucket versioning status changed while preparing the move")
          );
        }
        const sourceObject = await superUserDb.findObject(
          this.bucketId,
          sourceObjectName,
          "id,version,metadata,user_metadata,is_versioned",
          {
            forUpdate: true,
            dontErrorOnEmpty: false,
            excludeDeleteMarkers: true
          },
          sourceVersionId
        );
        if (sourceObject.id !== sourceObj.id || sourceObject.version !== sourceObj.version) {
          throw import_errors.ERRORS.ResourceLocked(new Error("Source object changed while preparing the move"));
        }
        const existingDestObject = await superUserDb.findObject(
          destinationBucket,
          destinationObjectName,
          "name,bucket_id,version,is_delete_marker,is_versioned",
          {
            dontErrorOnEmpty: true,
            forUpdate: true
          }
        );
        if (existingDestObject && !existingDestObject.is_delete_marker && !isSamePath) {
          throw import_errors.ERRORS.KeyAlreadyExists(destinationObjectName);
        }
        await superUserDb.asCaller().testPermission(
          (permissionDb) => this.authorizeMove(
            permissionDb,
            move,
            sourceObject,
            lockedStatuses,
            lockedVersionedMove,
            metadata,
            sourceObj.user_metadata
          )
        );
        let destObject;
        let shouldDeleteSourceContent = true;
        let sourceBytesFreed = (0, import_schemas.metadataSize)(sourceObject.metadata);
        let sourceObjectsFreed = 1;
        let sourceReplacedObject;
        let promotedSource;
        let wasNoncurrentSource = false;
        const wasOverwrite = Boolean(existingDestObject && !existingDestObject.is_delete_marker);
        const freedContent = [];
        let replacedDestination;
        if (!lockedVersionedMove) {
          await superUserDb.updateObject(
            this.bucketId,
            sourceObjectName,
            {
              name: destinationObjectName,
              bucket_id: destinationBucket,
              version: move.newVersion,
              owner,
              metadata,
              user_metadata: sourceObj.user_metadata
            },
            sourceVersionId
          );
          destObject = {
            ...sourceObject,
            name: destinationObjectName,
            bucket_id: destinationBucket,
            version: move.newVersion,
            owner,
            metadata
          };
        } else {
          const { deleted: deletedSource, promoted: deletedSourcePromoted } = await superUserDb.deleteObject(this.bucketId, sourceObjectName, sourceVersionId, {
            versioningStatus: lockedStatuses.source,
            owner,
            skipPromotion: isSamePath
          });
          promotedSource = deletedSourcePromoted;
          if (!deletedSource) {
            throw import_errors.ERRORS.AccessDenied("Object write was rejected by a database trigger");
          }
          wasNoncurrentSource = (0, import_database2.wasNoncurrentVersion)(deletedSource);
          const isMarkerWrite = deletedSource?.is_delete_marker && deletedSource.version !== sourceObject.version;
          if (deletedSource && isMarkerWrite) {
            shouldDeleteSourceContent = false;
            const freed = (0, import_database2.replacedContent)(deletedSource);
            sourceBytesFreed = (0, import_schemas.metadataSize)(freed?.metadata);
            sourceObjectsFreed = (0, import_schemas.objectsFreed)(freed);
            sourceReplacedObject = freed;
            if (freed) {
              freedContent.push({
                name: sourceObjectName,
                bucketId: this.bucketId,
                version: freed.version ?? void 0
              });
            }
          }
          destObject = await superUserDb.upsertObject(
            {
              bucket_id: destinationBucket,
              name: destinationObjectName,
              owner,
              metadata,
              user_metadata: sourceObj.user_metadata,
              version: move.newVersion
            },
            { versioningStatus: lockedStatuses.destination }
          );
          replacedDestination = (0, import_database2.replacedContent)(destObject);
          if (replacedDestination) {
            freedContent.push({
              name: destinationObjectName,
              bucketId: destinationBucket,
              version: replacedDestination.version ?? void 0
            });
          }
        }
        if (shouldDeleteSourceContent) {
          freedContent.push({
            name: sourceObjectName,
            bucketId: this.bucketId,
            version: sourceObj.version ?? void 0
          });
        }
        return {
          destObject,
          freedContent,
          sourceVersion: sourceObject.version,
          sourceMetadata: sourceObject.metadata,
          sourceBytesFreed,
          sourceObjectsFreed,
          sourceReplacedObject,
          promotedSource,
          wasNoncurrentSource,
          wasOverwrite,
          replacedDestination,
          committedAt: Date.now()
        };
      });
      const { committedAt } = moved;
      await Promise.allSettled(
        moved.freedContent.map(
          (content) => import_events.ObjectAdminDelete.send({
            name: content.name,
            bucketId: content.bucketId,
            tenant: this.db.tenant(),
            version: content.version,
            reqId: this.db.reqId,
            sbReqId: this.db.sbReqId
          })
        )
      );
      await Promise.allSettled([
        import_events.ObjectRemovedMove.notify(
          {
            tenant: this.db.tenant(),
            name: sourceObjectName,
            bucketId: this.bucketId,
            reqId: this.db.reqId,
            sbReqId: this.db.sbReqId,
            version: moved.sourceVersion ?? null,
            metadata: moved.sourceMetadata,
            bytesChanged: -moved.sourceBytesFreed || 0,
            objectsChanged: -moved.sourceObjectsFreed || 0,
            // The marker reused the null-version row's slot in place (SUSPENDED),
            // which can differ from the source version this event otherwise describes
            ...(0, import_events.replacedObjectField)(moved.sourceReplacedObject)
          },
          committedAt,
          {
            purgeCache: true,
            purgeCacheVersionId: moved.wasNoncurrentSource ? sourceVersionId : void 0
          }
        ),
        import_events.ObjectCreatedMove.notify(
          {
            tenant: this.db.tenant(),
            name: destinationObjectName,
            version: move.newVersion,
            bucketId: destinationBucket,
            metadata,
            uploadType,
            // A same-path move under SUSPENDED versioning can overwrite the
            // destination's current row (e.g. version restore)
            // report its size here rather than reporting it as a separate event
            bytesChanged: (0, import_schemas.metadataSize)(metadata) - (0, import_schemas.metadataSize)(moved.replacedDestination?.metadata),
            objectsChanged: 1 - (0, import_schemas.objectsFreed)(moved.replacedDestination),
            ...(0, import_events.replacedObjectField)(moved.replacedDestination),
            oldObject: {
              name: sourceObjectName,
              bucketId: this.bucketId,
              version: moved.sourceVersion ?? null,
              metadata: moved.sourceMetadata
            },
            reqId: this.db.reqId,
            sbReqId: this.db.sbReqId
          },
          // +1 over the paired ObjectRemovedMove above
          // a same-path move puts both on the same key and this one is the key's actual final state
          // Harmless when the keys differ, since nothing else compares applyTime across different keys
          committedAt + 1,
          { purgeCache: Boolean(moved.replacedDestination) || moved.wasOverwrite }
        ),
        // An older row silently became current at the source path.
        // No bytes changed, but this should be logged and CDN must be invalidated
        ...moved.promotedSource ? [
          import_events.ObjectPromotedMove.notify(
            {
              tenant: this.db.tenant(),
              name: sourceObjectName,
              bucketId: this.bucketId,
              reqId: this.db.reqId,
              sbReqId: this.db.sbReqId,
              version: moved.promotedSource.version ?? null,
              metadata: moved.promotedSource.metadata,
              bytesChanged: 0,
              objectsChanged: 0
            },
            // +1 to ensure this event is applied last
            committedAt + 1,
            { purgeCache: true }
          )
        ] : []
      ]);
      return { destObject: moved.destObject };
    } catch (e) {
      if (!await (0, import_uploader.isCommittedVersion)(
        this.db,
        destinationBucket,
        destinationObjectName,
        move.newVersion
      )) {
        await (0, import_uploader.cleanupUncommittedObject)(
          this.db,
          destinationBucket,
          destinationObjectName,
          move.newVersion
        );
      }
      throw e;
    }
  }
  /**
   * Search objects by prefix
   * @param prefix
   * @param options
   */
  async searchObjects(prefix, options) {
    if (!options.exactMatch && prefix.length > 0 && !prefix.endsWith("/")) {
      prefix = `${prefix}/`;
    }
    return this.db.searchObjects(this.bucketId, prefix, options);
  }
  async listObjectsV2(options) {
    const limit = Math.min(options?.maxKeys || 1e3, 1e3);
    const prefix = options?.prefix || "";
    const delimiter = options?.delimiter;
    const cursor = options?.cursor ? decodeContinuationToken(
      options.cursor,
      options.s3Compatible ? S3_ALLOWED_CONTINUATION_TOKEN_KEYS : void 0,
      options.s3Compatible ? S3_ALLOWED_CONTINUATION_TOKEN_VALUES : void 0
    ) : void 0;
    const noncurrentVersions = resolveLockedListParam(
      "noncurrentVersions",
      cursor,
      options?.noncurrentVersions
    );
    const deleteMarkers = resolveLockedListParam("deleteMarkers", cursor, options?.deleteMarkers);
    const exactMatch = resolveLockedListParam("exactMatch", cursor, options?.exactMatch?.toString()) === "true";
    if (exactMatch && cursor && options?.prefix !== void 0 && options.prefix !== cursor.startAfter) {
      throw import_errors.ERRORS.InvalidParameter("prefix", {
        message: `prefix must match the value used to obtain this continuation token (expected "${cursor.startAfter}")`
      });
    }
    const multiRow = noncurrentVersions === "only" || noncurrentVersions === "include";
    let searchResult = await this.db.listObjectsV2(this.bucketId, {
      prefix: options?.prefix,
      delimiter: options?.delimiter,
      maxKeys: limit + 1,
      nextToken: cursor?.startAfter,
      startAfter: cursor?.startAfter || options?.startAfter,
      sortBy: {
        // Sort order keeps its existing behavior of silently preferring the cursor value.
        order: cursor?.sortOrder || options?.sortBy?.order,
        column: cursor?.sortColumn || options?.sortBy?.column,
        after: cursor?.sortColumnAfter,
        afterVersion: cursor?.afterVersion,
        afterArchivedAt: cursor?.afterArchivedAt
      },
      noncurrentVersions,
      deleteMarkers,
      exactMatch
    });
    let prevPrefix = "";
    if (delimiter && !exactMatch) {
      const delimitedResults = [];
      for (const object of searchResult) {
        let idx = object.name.slice(prefix.length).indexOf(delimiter);
        if (idx >= 0) {
          idx = prefix.length + idx + delimiter.length;
          const currPrefix = object.name.substring(0, idx);
          if (currPrefix === prevPrefix) {
            continue;
          }
          prevPrefix = currPrefix;
          delimitedResults.push({
            id: null,
            name: currPrefix,
            bucket_id: this.bucketId,
            updated_at: object.updated_at,
            created_at: object.created_at,
            last_accessed_at: object.last_accessed_at
          });
          continue;
        }
        delimitedResults.push(object);
      }
      searchResult = delimitedResults;
    }
    const isTruncated = searchResult.length > limit;
    const resultCount = isTruncated ? limit : searchResult.length;
    const folders = [];
    const objects = [];
    for (let index = 0; index < resultCount; index++) {
      const obj = searchResult[index];
      if (obj.id === null) {
        folders.push(
          delimiter && !obj.name.endsWith(delimiter) ? { ...obj, name: obj.name + delimiter } : obj
        );
      } else {
        objects.push(obj);
      }
    }
    let nextContinuationToken;
    let nextCursorKey;
    if (isTruncated) {
      const lastObject = searchResult[resultCount - 1];
      const sortColumn = cursor?.sortColumn || options?.sortBy?.column;
      const needsTiebreak = sortColumn && sortColumn !== "name";
      nextContinuationToken = encodeContinuationToken({
        startAfter: lastObject.name,
        sortOrder: cursor?.sortOrder || options?.sortBy?.order,
        sortColumn,
        sortColumnAfter: needsTiebreak && lastObject[sortColumn] ? new Date(lastObject[sortColumn]).toISOString() : void 0,
        afterVersion: multiRow ? lastObject.version ?? void 0 : void 0,
        afterArchivedAt: multiRow ? lastObject.archived_at ? new Date(lastObject.archived_at).toISOString() : "infinity" : void 0,
        noncurrentVersions,
        deleteMarkers,
        exactMatch: exactMatch ? "true" : void 0
      });
      nextCursorKey = lastObject.name;
    }
    return {
      hasNext: isTruncated,
      nextCursor: nextContinuationToken,
      nextCursorKey,
      folders,
      objects
    };
  }
  /**
   * Generates a signed url for accessing an object securely
   * @param objectName
   * @param expiresIn seconds
   * @param metadata
   */
  async signObjectUrl(objectName, expiresIn, metadata, versionId) {
    await this.findObject(objectName, "id", void 0, versionId);
    metadata = metadata || {};
    for (const key in metadata) {
      if (!Object.prototype.hasOwnProperty.call(metadata, key)) {
        continue;
      }
      if (!metadata[key]) {
        delete metadata[key];
      }
    }
    delete metadata["role"];
    delete metadata["upsert"];
    delete metadata["owner"];
    const urlToSign = `${this.bucketId}/${objectName}`;
    const { urlSigningKey } = await (0, import_database.getJwtSecret)(this.db.tenantId);
    const token = await (0, import_auth.signJWT)(
      {
        ...metadata,
        url: urlToSign,
        scope: import_auth.SIGNED_URL_SCOPE_DOWNLOAD,
        ...versionId ? { versionId } : {}
      },
      urlSigningKey,
      expiresIn
    );
    let urlPath = "object";
    if (metadata?.transformations) {
      urlPath = "render/image";
    }
    return `/${urlPath}/sign/${encodeQuestionMarks(urlToSign)}?token=${token}`;
  }
  /**
   * Generates multiple signed urls
   * @param paths
   * @param expiresIn
   */
  async signObjectUrls(paths, expiresIn) {
    let results;
    if (paths.length <= import_limits.MAX_OBJECTS_PER_LOOKUP_BATCH) {
      results = await this.findObjects(paths, "name");
    } else {
      results = [];
      for (let i = 0; i < paths.length; i += import_limits.MAX_OBJECTS_PER_LOOKUP_BATCH) {
        const pathsSubset = paths.slice(i, i + import_limits.MAX_OBJECTS_PER_LOOKUP_BATCH);
        const objects = await this.findObjects(pathsSubset, "name");
        results.push(...objects);
      }
    }
    const nameSet = /* @__PURE__ */ new Set();
    for (const { name } of results) {
      nameSet.add(name);
    }
    const { urlSigningKey } = await (0, import_database.getJwtSecret)(this.db.tenantId);
    return Promise.all(
      paths.map(async (path) => {
        let error = null;
        let signedURL = null;
        if (nameSet.has(path)) {
          const urlToSign = `${this.bucketId}/${path}`;
          const token = await (0, import_auth.signJWT)(
            { url: urlToSign, scope: import_auth.SIGNED_URL_SCOPE_DOWNLOAD },
            urlSigningKey,
            expiresIn
          );
          signedURL = `/object/sign/${encodeQuestionMarks(urlToSign)}?token=${token}`;
        } else {
          error = "Either the object does not exist or you do not have access to it";
        }
        return {
          error,
          path,
          signedURL
        };
      })
    );
  }
  /**
   * Generates a signed url for uploading an object
   * @param objectName
   * @param url
   * @param expiresIn seconds
   * @param owner
   * @param options
   */
  async signUploadObjectUrl(objectName, url, expiresIn, owner, options) {
    await this.uploader.canUpload({
      bucketId: this.bucketId,
      objectName,
      owner,
      isUpsert: options?.upsert ?? false,
      userMetadata: options?.userMetadata,
      metadata: options?.metadata
    });
    const { urlSigningKey } = await (0, import_database.getJwtSecret)(this.db.tenantId);
    const token = await (0, import_auth.signJWT)(
      { owner, url, upsert: Boolean(options?.upsert), scope: import_auth.SIGNED_URL_SCOPE_UPLOAD },
      urlSigningKey,
      expiresIn
    );
    return { url: `/object/upload/sign/${encodeQuestionMarks(url)}?token=${token}`, token };
  }
  /**
   * Verify a signed-URL token for a specific object, enforcing that it was issued
   * for the requested action. This is the single place that validates a signed
   * token: signature, scope, object-path binding, and expiry.
   * @param token
   * @param objectName
   * @param scope the action the token must be authorized for (download or upload)
   */
  async verifyObjectSignature(token, objectName, scope) {
    const { secret: jwtSecret, urlSigningJwks } = await (0, import_database.getJwtSecret)(this.db.tenantId);
    let payload;
    try {
      payload = await (0, import_auth.verifySignedUrlJWT)(
        token,
        jwtSecret,
        urlSigningJwks
      );
    } catch (e) {
      const err = e;
      throw import_errors.ERRORS.InvalidJWT(err);
    }
    const hasValidScope = scope === import_auth.SIGNED_URL_SCOPE_UPLOAD ? (0, import_auth.isUploadScopedToken)(payload) : (0, import_auth.isDownloadScopedToken)(payload);
    if (!hasValidScope) {
      throw import_errors.ERRORS.InvalidSignature(`Token is not scoped for ${scope}`);
    }
    if (payload.url !== `${this.bucketId}/${objectName}`) {
      throw import_errors.ERRORS.InvalidSignature();
    }
    if (typeof payload.exp !== "number" || !Number.isFinite(payload.exp * 1e3)) {
      throw import_errors.ERRORS.InvalidSignature();
    }
    if (payload.exp * 1e3 < Date.now()) {
      throw import_errors.ERRORS.ExpiredSignature();
    }
    return payload;
  }
}
const S3_CONTINUATION_TOKEN_PART_MAP = {
  l: "startAfter",
  // Accept legacy o:asc tokens. TODO: remove after old tokens expire.
  o: "sortOrder"
};
const CONTINUATION_TOKEN_PART_MAP = {
  ...S3_CONTINUATION_TOKEN_PART_MAP,
  c: "sortColumn",
  a: "sortColumnAfter",
  v: "afterVersion",
  r: "afterArchivedAt",
  n: "noncurrentVersions",
  d: "deleteMarkers",
  e: "exactMatch"
};
const CONTINUATION_TOKEN_DEFAULTS = {
  // Keep default-valued fields out of newly issued tokens so an older pod can
  // decode tokens produced during a rolling deployment.
  sortOrder: "asc",
  sortColumn: "name",
  noncurrentVersions: "exclude",
  deleteMarkers: "exclude",
  exactMatch: "false"
};
const isDefaultTokenParam = (key) => key in CONTINUATION_TOKEN_DEFAULTS;
function resolveLockedListParam(name, cursor, requested) {
  const stored = cursor?.[name];
  if (stored === void 0) {
    return requested ?? CONTINUATION_TOKEN_DEFAULTS[name];
  }
  if (requested !== void 0 && requested !== stored) {
    throw import_errors.ERRORS.InvalidParameter(name, {
      message: `${name} must match the value used to obtain this continuation token (expected "${stored}")`
    });
  }
  return stored;
}
function encodeContinuationToken(tokenInfo) {
  let result = "";
  for (const [k, v] of Object.entries(CONTINUATION_TOKEN_PART_MAP)) {
    const value = tokenInfo[v];
    if (value && !(isDefaultTokenParam(v) && value === CONTINUATION_TOKEN_DEFAULTS[v])) {
      result += `${k}:${value}
`;
    }
  }
  return Buffer.from(result.slice(0, -1)).toString("base64");
}
const CONTINUATION_TOKEN_TRI_STATE_VALUES = new Set(
  import_schemas.OBJECT_LISTING_FILTER_MODES
);
const CONTINUATION_TOKEN_BOOLEAN_VALUES = /* @__PURE__ */ new Set(["true", "false"]);
const CONTINUATION_TOKEN_SORT_ORDER_VALUES = /* @__PURE__ */ new Set(["asc", "desc"]);
const CONTINUATION_TOKEN_SORT_COLUMN_VALUES = /* @__PURE__ */ new Set([
  "name",
  "created_at",
  "updated_at"
]);
const CONTINUATION_TOKEN_ALLOWED_VALUES = {
  o: CONTINUATION_TOKEN_SORT_ORDER_VALUES,
  c: CONTINUATION_TOKEN_SORT_COLUMN_VALUES,
  n: CONTINUATION_TOKEN_TRI_STATE_VALUES,
  d: CONTINUATION_TOKEN_TRI_STATE_VALUES,
  e: CONTINUATION_TOKEN_BOOLEAN_VALUES
};
const S3_ALLOWED_CONTINUATION_TOKEN_KEYS = new Set(Object.keys(S3_CONTINUATION_TOKEN_PART_MAP));
const S3_ALLOWED_CONTINUATION_TOKEN_VALUES = {
  o: /* @__PURE__ */ new Set(["asc"])
};
function decodeContinuationToken(token, allowedKeys, routeAllowedValues) {
  const decodedParts = Buffer.from(token, "base64").toString().split("\n");
  const result = {
    ...CONTINUATION_TOKEN_DEFAULTS,
    startAfter: ""
  };
  for (const part of decodedParts) {
    const partMatch = part.match(/^(\S):(.*)/);
    if (!partMatch || partMatch.length !== 3 || !(partMatch[1] in CONTINUATION_TOKEN_PART_MAP)) {
      throw import_errors.ERRORS.InvalidParameter("continuation token");
    }
    if (allowedKeys && !allowedKeys.has(partMatch[1])) {
      throw import_errors.ERRORS.InvalidParameter("continuation token");
    }
    const routeValues = routeAllowedValues?.[partMatch[1]];
    if (routeValues && !routeValues.has(partMatch[2])) {
      throw import_errors.ERRORS.InvalidParameter("continuation token");
    }
    const allowedValues = CONTINUATION_TOKEN_ALLOWED_VALUES[partMatch[1]];
    if (allowedValues && !allowedValues.has(partMatch[2])) {
      throw import_errors.ERRORS.InvalidParameter("continuation token");
    }
    result[CONTINUATION_TOKEN_PART_MAP[partMatch[1]]] = partMatch[2];
  }
  return result;
}
function encodeQuestionMarks(path) {
  return path.replaceAll("?", "%3F");
}
// Annotate the CommonJS export names for ESM import in node:
0 && (module.exports = {
  ObjectStorage
});
//# sourceMappingURL=object.js.map
