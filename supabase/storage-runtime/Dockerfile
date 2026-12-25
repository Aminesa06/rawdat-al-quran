ARG BASE_IMAGE=public.ecr.aws/supabase/storage-api:v1.112.4@sha256:a312c1b1b0b241fe9bdddcd53f006056d9660db1c9e2e2bcca2180db0e0a77e8
FROM ${BASE_IMAGE}

# These are the validated runtime files copied from the local v1.112.4 service.
COPY object.js /app/dist/storage/object.js
COPY pg.js /app/dist/storage/database/pg.js

RUN node --check /app/dist/storage/object.js \
 && node --check /app/dist/storage/database/pg.js
