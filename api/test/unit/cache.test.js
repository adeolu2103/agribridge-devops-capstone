
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  createClient: vi.fn(),
  logger: {
    info: vi.fn(),
    warn: vi.fn(),
  },
  cacheOperations: {
    inc: vi.fn(),
  },
  config: {
    cache: {
      enabled: true,
      url: 'redis://user:secret@localhost:6379',
      ttlSeconds: 30,
    },
  },
}));

vi.mock('redis', () => ({
  createClient: mocks.createClient,
}));

vi.mock('../../src/config.js', () => ({
  default: mocks.config,
}));

vi.mock('../../src/logger.js', () => ({
  default: mocks.logger,
}));

vi.mock('../../src/metrics.js', () => ({
  cacheOperations: mocks.cacheOperations,
}));

import {
  cacheGet,
  cacheSet,
  cacheInvalidate,
  checkCache,
  closeCache,
  initCache,
  isConnected,
} from '../../src/cache.js';

describe('Redis cache', () => {
  afterEach(async () => {
    await closeCache();
  });
  let client;
  let events;

  beforeEach(() => {
    vi.clearAllMocks();

    mocks.config.cache.enabled = true;
    mocks.config.cache.url = 'redis://user:secret@localhost:6379';
    mocks.config.cache.ttlSeconds = 30;

    events = {};

    client = {
      on: vi.fn((event, callback) => {
        events[event] = callback;
        return client;
      }),
      connect: vi.fn().mockResolvedValue(undefined),
      get: vi.fn(),
      set: vi.fn().mockResolvedValue('OK'),
      scanIterator: vi.fn(),
      del: vi.fn().mockResolvedValue(1),
      ping: vi.fn().mockResolvedValue('PONG'),
      quit: vi.fn().mockResolvedValue('OK'),
    };

    mocks.createClient.mockReturnValue(client);
  });

  describe('initCache', () => {
    it('does not create a Redis client when caching is disabled', async () => {
      mocks.config.cache.enabled = false;

      const result = await initCache();

      expect(result).toBeNull();
      expect(mocks.createClient).not.toHaveBeenCalled();
      expect(mocks.logger.info).toHaveBeenCalledWith(
        'cache disabled by configuration',
      );
      expect(isConnected()).toBe(false);
    });

    it('connects and reports a ready Redis client', async () => {
      const result = await initCache();

      expect(result).toBe(client);
      expect(client.connect).toHaveBeenCalledOnce();
      expect(client.on).toHaveBeenCalledTimes(3);

      events.ready();

      expect(isConnected()).toBe(true);
      expect(mocks.logger.info).toHaveBeenCalledWith(
        'cache connected',
        { url: 'redis://user:***@localhost:6379' },
      );
    });

    it('continues without Redis when startup connection fails', async () => {
      client.connect.mockRejectedValueOnce(new Error('connection refused'));

      const result = await initCache();

      expect(result).toBe(client);
      expect(isConnected()).toBe(false);
      expect(mocks.logger.warn).toHaveBeenCalledWith(
        'cache unavailable at startup; continuing without it',
        { err: 'connection refused' },
      );
    });

    it('marks the cache disconnected after an error or end event', async () => {
      await initCache();
      events.ready();

      events.error(new Error('connection lost'));
      expect(isConnected()).toBe(false);
      expect(mocks.logger.warn).toHaveBeenCalledWith(
        'redis connection error',
        { err: 'connection lost' },
      );

      events.ready();
      events.end();

      expect(isConnected()).toBe(false);
    });
  });

  describe('cacheGet', () => {
    it('returns null and records a miss when disconnected', async () => {
      const result = await cacheGet('price-index');

      expect(result).toBeNull();
      expect(client.get).not.toHaveBeenCalled();
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'get',
        result: 'miss',
      });
    });

    it('returns parsed JSON on a cache hit', async () => {
      await initCache();
      events.ready();
      client.get.mockResolvedValueOnce('{"price":600000}');

      const result = await cacheGet('price-index');

      expect(result).toEqual({ price: 600000 });
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'get',
        result: 'hit',
      });
    });

    it('returns null and records a miss when the key is absent', async () => {
      await initCache();
      events.ready();
      client.get.mockResolvedValueOnce(null);

      const result = await cacheGet('missing-key');

      expect(result).toBeNull();
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'get',
        result: 'miss',
      });
    });

    it('handles invalid JSON without throwing', async () => {
      await initCache();
      events.ready();
      client.get.mockResolvedValueOnce('not-json');

      const result = await cacheGet('bad-value');

      expect(result).toBeNull();
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'get',
        result: 'error',
      });
      expect(mocks.logger.warn).toHaveBeenCalled();
    });

    it('handles Redis read errors without throwing', async () => {
      await initCache();
      events.ready();
      client.get.mockRejectedValueOnce(new Error('read failed'));

      const result = await cacheGet('price-index');

      expect(result).toBeNull();
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'get',
        result: 'error',
      });
    });
  });

  describe('cacheSet', () => {
    it('returns false when disconnected', async () => {
      const result = await cacheSet('price-index', { price: 600000 });

      expect(result).toBe(false);
      expect(client.set).not.toHaveBeenCalled();
    });

    it('stores JSON using the default TTL', async () => {
      await initCache();
      events.ready();

      const result = await cacheSet('price-index', { price: 600000 });

      expect(result).toBe(true);
      expect(client.set).toHaveBeenCalledWith(
        'price-index',
        '{"price":600000}',
        { EX: 30 },
      );
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'set',
        result: 'hit',
      });
    });

    it('uses an explicitly supplied TTL', async () => {
      await initCache();
      events.ready();

      await cacheSet('short-lived', { value: true }, 5);

      expect(client.set).toHaveBeenCalledWith(
        'short-lived',
        '{"value":true}',
        { EX: 5 },
      );
    });

    it('handles Redis write errors without throwing', async () => {
      await initCache();
      events.ready();
      client.set.mockRejectedValueOnce(new Error('write failed'));

      const result = await cacheSet('price-index', { price: 600000 });

      expect(result).toBe(false);
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'set',
        result: 'error',
      });
      expect(mocks.logger.warn).toHaveBeenCalled();
    });
  });

  describe('cacheInvalidate', () => {
    it('returns zero when disconnected', async () => {
      const result = await cacheInvalidate('price:');

      expect(result).toBe(0);
      expect(client.scanIterator).not.toHaveBeenCalled();
    });

    it('deletes every matching key and returns the count', async () => {
      await initCache();
      events.ready();

      client.scanIterator.mockReturnValue(
        (async function* () {
          yield 'price:maize';
          yield 'price:rice';
        })(),
      );

      const result = await cacheInvalidate('price:');

      expect(result).toBe(2);
      expect(client.scanIterator).toHaveBeenCalledWith({
        MATCH: 'price:*',
        COUNT: 100,
      });
      expect(client.del).toHaveBeenCalledTimes(2);
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'invalidate',
        result: 'hit',
      });
    });

    it('returns the number already deleted if scanning fails', async () => {
      await initCache();
      events.ready();

      client.scanIterator.mockReturnValue(
        (async function* () {
          yield 'price:maize';
          throw new Error('scan failed');
        })(),
      );

      const result = await cacheInvalidate('price:');

      expect(result).toBe(1);
      expect(mocks.cacheOperations.inc).toHaveBeenCalledWith({
        operation: 'invalidate',
        result: 'error',
      });
      expect(mocks.logger.warn).toHaveBeenCalled();
    });
  });

  describe('checkCache', () => {
    it('reports a disabled cache as skipped', async () => {
      mocks.config.cache.enabled = false;

      await expect(checkCache()).resolves.toEqual({
        ok: true,
        skipped: true,
      });
    });

    it('reports a disconnected cache', async () => {
      await expect(checkCache()).resolves.toEqual({
        ok: false,
        reason: 'not connected',
      });
    });

    it('pings Redis when connected', async () => {
      await initCache();
      events.ready();

      const result = await checkCache();

      expect(result.ok).toBe(true);
      expect(result).toHaveProperty('latencyMs');
      expect(client.ping).toHaveBeenCalledOnce();
    });

    it('propagates a Redis ping failure', async () => {
      await initCache();
      events.ready();
      client.ping.mockRejectedValueOnce(new Error('ping failed'));

      await expect(checkCache()).rejects.toThrow('ping failed');
    });
  });

  describe('closeCache', () => {
    it('quits a connected client and marks it disconnected', async () => {
      await initCache();
      events.ready();

      await closeCache();

      expect(client.quit).toHaveBeenCalledOnce();
      expect(isConnected()).toBe(false);
    });

    it('does not quit a disconnected client', async () => {
      await initCache();

      await closeCache();

      expect(client.quit).not.toHaveBeenCalled();
      expect(isConnected()).toBe(false);
    });

    it('does not throw if quitting Redis fails', async () => {
      await initCache();
      events.ready();
      client.quit.mockRejectedValueOnce(new Error('already closed'));

      await expect(closeCache()).resolves.toBeUndefined();
      expect(isConnected()).toBe(false);
    });
  });
});
