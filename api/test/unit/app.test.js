import { describe, it, expect, vi } from 'vitest';

describe('createApp proxy configuration', () => {
  it('disables Express proxy trust when TRUST_PROXY is false', async () => {
    vi.resetModules();
    vi.stubEnv('TRUST_PROXY', 'false');

    try {
      const { default: config } = await import('../../src/config.js');
      const { createApp } = await import('../../src/app.js');

      const app = createApp();

      expect(config.trustProxy).toBe(false);
      expect(app.get('trust proxy')).toBe(false);
    } finally {
      vi.unstubAllEnvs();
      vi.resetModules();
    }
  });
});