import Fastify from 'fastify';
import helmet from '@fastify/helmet';
import { ReportModelSchema } from './types.js';
import { MAX_BODY_BYTES, verifySignature } from './security.js';
import { renderReport } from './render-report.js';

const secret = process.env.REPORT_RENDERER_SECRET;
if (!secret) throw new Error('REPORT_RENDERER_SECRET is required');
const app = Fastify({ bodyLimit: MAX_BODY_BYTES, logger: { redact: ['req.headers.x-report-signature', 'req.headers.x-report-timestamp'] } });
await app.register(helmet);
app.addContentTypeParser('application/json', { parseAs: 'string' }, (_request, body, done) => done(null, body));
app.post('/render', async (request, reply) => {
  const raw = typeof request.body === 'string' ? request.body : '';
  if (Buffer.byteLength(raw, 'utf8') > MAX_BODY_BYTES) return reply.code(413).send({ error: 'Payload too large' });
  if (!verifySignature(secret, request.headers['x-report-timestamp'] as string, request.headers['x-report-signature'] as string, raw)) return reply.code(401).send({ error: 'Unauthorized' });
  let decoded: unknown;
  try { decoded = JSON.parse(raw); } catch { return reply.code(400).send({ error: 'Invalid JSON' }); }
  const parsed = ReportModelSchema.safeParse(decoded);
  if (!parsed.success) return reply.code(400).send({ error: 'Invalid report model' });
  try {
    const pdf = await renderReport(parsed.data);
    if (pdf.length < 5 || pdf.subarray(0, 4).toString() !== '%PDF') return reply.code(500).send({ error: 'Invalid PDF' });
    return reply.type('application/pdf').send(pdf);
  } catch (error) {
    request.log.error({ err: error instanceof Error ? error.message : 'unknown' }, 'render failed');
    return reply.code(500).send({ error: 'PDF rendering failed' });
  }
});
app.get('/healthz', async () => ({ ok: true }));
await app.listen({ host: '0.0.0.0', port: Number(process.env.PORT ?? 8080) });
