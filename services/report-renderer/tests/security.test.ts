import { describe, expect, it } from 'vitest';
import { sign, verifySignature, MAX_CLOCK_SKEW_SECONDS } from '../src/security.js';

describe('renderer request security', () => {
  it('accepts a valid current signature', () => {
    const now = 1_700_000_000_000;
    const ts = String(Math.floor(now / 1000));
    expect(verifySignature('secret', ts, sign('secret', ts, '{"x":1}'), '{"x":1}', now)).toBe(true);
  });
  it('rejects expired timestamps and altered bodies', () => {
    const now = 1_700_000_000_000;
    const ts = String(Math.floor(now / 1000) - MAX_CLOCK_SKEW_SECONDS - 1);
    expect(verifySignature('secret', ts, sign('secret', ts, 'body'), 'body', now)).toBe(false);
    const current = String(Math.floor(now / 1000));
    expect(verifySignature('secret', current, sign('secret', current, 'body'), 'changed', now)).toBe(false);
  });
});
