import { describe, it, expect, beforeEach } from 'vitest';
import { Clarinet, Tx, Chain, Account, types } from '@hirosystems/clarinet-sdk';

describe('Performance Analytics Contract Tests', () => {
  let chain: Chain;
  let accounts: Map<string, Account>;
  let deployer: Account;
  let user1: Account;
  let user2: Account;

  beforeEach(() => {
    const clarinet = Clarinet.new();
    chain = clarinet.chain;
    accounts = clarinet.accounts;
    deployer = accounts.get('deployer')!;
    user1 = accounts.get('wallet_1')!;
    user2 = accounts.get('wallet_2')!;
  });

  describe('Metric Configuration', () => {
    it('should create a new metric configuration successfully', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'create-metric-config',
          [
            types.ascii('response-time'),
            types.ascii('API response time in milliseconds'),
            types.ascii('ms'),
            types.ascii('gauge')
          ],
          deployer.address
        )
      ]);

      expect(block.receipts).toHaveLength(1);
      expect(block.receipts[0].result).toEqual(types.ok(types.ascii('response-time')));
    });

    it('should fail to create duplicate metric configuration', () => {
      chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'create-metric-config',
          [
            types.ascii('cpu-usage'),
            types.ascii('CPU utilization percentage'),
            types.ascii('%'),
            types.ascii('gauge')
          ],
          deployer.address
        )
      ]);

      const block = chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'create-metric-config',
          [
            types.ascii('cpu-usage'),
            types.ascii('Duplicate CPU metric'),
            types.ascii('%'),
            types.ascii('gauge')
          ],
          deployer.address
        )
      ]);

      expect(block.receipts[0].result).toEqual(types.err(types.uint(104))); // ERR_ALREADY_EXISTS
    });
  });

  describe('Authorization', () => {
    it('should authorize a user to record metrics', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'authorize-recorder',
          [types.principal(user1.address)],
          deployer.address
        )
      ]);

      expect(block.receipts[0].result).toEqual(types.ok(types.bool(true)));

      // Verify authorization
      const authCheck = chain.callReadOnlyFn(
        'Perf-Analytics_MetTrackin',
        'is-authorized-recorder',
        [types.principal(user1.address)],
        deployer.address
      );

      expect(authCheck.result).toEqual(types.bool(true));
    });

    it('should revoke user authorization', () => {
      // First authorize
      chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'authorize-recorder',
          [types.principal(user1.address)],
          deployer.address
        )
      ]);

      // Then revoke
      const block = chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'revoke-recorder',
          [types.principal(user1.address)],
          deployer.address
        )
      ]);

      expect(block.receipts[0].result).toEqual(types.ok(types.bool(true)));

      // Verify revocation
      const authCheck = chain.callReadOnlyFn(
        'Perf-Analytics_MetTrackin',
        'is-authorized-recorder',
        [types.principal(user1.address)],
        deployer.address
      );

      expect(authCheck.result).toEqual(types.bool(false));
    });
  });

  describe('Metric Recording', () => {
    beforeEach(() => {
      // Setup: Create metric config and authorize user
      chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'create-metric-config',
          [
            types.ascii('memory-usage'),
            types.ascii('Memory usage in MB'),
            types.ascii('MB'),
            types.ascii('gauge')
          ],
          deployer.address
        ),
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'authorize-recorder',
          [types.principal(user1.address)],
          deployer.address
        )
      ]);
    });

    it('should record a metric successfully', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'record-metric',
          [
            types.ascii('memory-usage'),
            types.uint(512),
            types.ascii('system'),
            types.ascii('Server memory usage at peak time')
          ],
          user1.address
        )
      ]);

      expect(block.receipts[0].result).toEqual(types.ok(types.uint(1))); // First metric ID should be 1
    });

    it('should update metric statistics after recording', () => {
      // Record first metric
      chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'record-metric',
          [
            types.ascii('memory-usage'),
            types.uint(100),
            types.ascii('system'),
            types.ascii('Initial reading')
          ],
          user1.address
        )
      ]);

      // Record second metric
      chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'record-metric',
          [
            types.ascii('memory-usage'),
            types.uint(200),
            types.ascii('system'),
            types.ascii('Second reading')
          ],
          user1.address
        )
      ]);

      // Check statistics
      const stats = chain.callReadOnlyFn(
        'Perf-Analytics_MetTrackin',
        'get-metric-stats',
        [types.ascii('memory-usage')],
        deployer.address
      );

      const statsData = stats.result.expectSome();
      expect(statsData['total-count']).toEqual(types.uint(2));
      expect(statsData['sum-value']).toEqual(types.uint(300));
      expect(statsData['min-value']).toEqual(types.uint(100));
      expect(statsData['max-value']).toEqual(types.uint(200));
      expect(statsData['average']).toEqual(types.uint(150));
    });

    it('should fail to record metric without authorization', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'record-metric',
          [
            types.ascii('memory-usage'),
            types.uint(256),
            types.ascii('system'),
            types.ascii('Unauthorized attempt')
          ],
          user2.address // user2 is not authorized
        )
      ]);

      expect(block.receipts[0].result).toEqual(types.err(types.uint(100))); // ERR_NOT_AUTHORIZED
    });
  });

  describe('User Profiles', () => {
    beforeEach(() => {
      // Setup metric and authorization
      chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'create-metric-config',
          [
            types.ascii('disk-usage'),
            types.ascii('Disk usage percentage'),
            types.ascii('%'),
            types.ascii('gauge')
          ],
          deployer.address
        ),
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'authorize-recorder',
          [types.principal(user1.address)],
          deployer.address
        )
      ]);
    });

    it('should create and update user profile when recording metrics', () => {
      // Record multiple metrics
      chain.mineBlock([
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'record-metric',
          [
            types.ascii('disk-usage'),
            types.uint(75),
            types.ascii('storage'),
            types.ascii('Disk usage check 1')
          ],
          user1.address
        ),
        Tx.contractCall(
          'Perf-Analytics_MetTrackin',
          'record-metric',
          [
            types.ascii('disk-usage'),
            types.uint(80),
            types.ascii('storage'),
            types.ascii('Disk usage check 2')
          ],
          user1.address
        )
      ]);

      // Check user profile
      const profile = chain.callReadOnlyFn(
        'Perf-Analytics_MetTrackin',
        'get-user-profile',
        [types.principal(user1.address)],
        deployer.address
      );

      const profileData = profile.result.expectSome();
      expect(profileData['total-metrics-recorded']).toEqual(types.uint(2));
      expect(profileData['performance-score']).toEqual(types.uint(20)); // 2 * 10 base score
    });
  });

  describe('Read-Only Functions', () => {
    it('should return contract owner correctly', () => {
      const owner = chain.callReadOnlyFn(
        'Perf-Analytics_MetTrackin',
        'get-contract-owner',
        [],
        deployer.address
      );

      expect(owner.result).toEqual(types.principal(deployer.address));
    });

    it('should return current metric counter', () => {
      const counter = chain.callReadOnlyFn(
        'Perf-Analytics_MetTrackin',
        'get-metric-counter',
        [],
        deployer.address
      );

      expect(counter.result).toEqual(types.uint(0)); // Initially 0
    });

    it('should return none for non-existent metric config', () => {
      const config = chain.callReadOnlyFn(
        'Perf-Analytics_MetTrackin',
        'get-metric-config',
        [types.ascii('non-existent-metric')],
        deployer.address
      );

      expect(config.result).toEqual(types.none());
    });
  });
});