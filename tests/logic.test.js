
'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const E = require('../site/logic.js');

const input = {
  batch: 'rb-101',
  material: 'Paper',
  weight: '25.50',
  contamination: '10'
};

const now = '2030-05-20T10:00:00.000Z';

test('registers normalized batch with V2 calculations without mutating source', () => {
  const old = [];
  const next = E.register(old, input, '1', now);

  assert.equal(old.length, 0);
  assert.deepEqual(next[0], {
    id: '1',
    batch: 'RB-101',
    material: 'Paper',
    weight: 25.5,
    contamination: 10,
    recoverableWeight: 22.95,
    residualWeight: 2.55,
    createdAt: now,
    status: 'pending'
  });
});

test('rejects duplicate batch IDs even after processing', () => {
  const r = E.register([], input, '1', now);

  assert.throws(
    () => E.register(r, {...input, batch: 'RB-101'}, '2', now),
    /already registered/
  );

  assert.throws(
    () => E.register(E.process(r, '1', now), input, '2', now),
    /already registered/
  );
});

test('allows independent batches with the same material and sums weights', () => {
  const r = E.register(
    E.register([], input, '1', now),
    {...input, batch: 'RB-102', weight: '10.25'},
    '2',
    now
  );

  assert.deepEqual(E.totals(r), {
    total: 2,
    pending: 2,
    processed: 0,
    weight: 35.75
  });
});

test('validates ID, material and weight boundaries', () => {
  for (const bad of [
    {batch: '101'},
    {material: 'Food'},
    ...['', '0', '-1', '1000.01', '2.345', 'NaN', '1e2']
      .map(weight => ({weight}))
  ]) {
    assert.throws(
      () => E.register([], {...input, ...bad}, '1', now)
    );
  }

  for (const weight of ['0.01', '1000']) {
    assert.equal(
      E.register([], {...input, weight}, '1', now)[0].weight,
      Number(weight)
    );
  }
});

test('processes a pending batch and retains intake and V2 details', () => {
  const r = E.register([], input, '1', now);
  const next = E.process(r, '1', now);

  assert.equal(r[0].status, 'pending');
  assert.equal(next[0].status, 'processed');
  assert.equal(next[0].weight, 25.5);
  assert.equal(next[0].contamination, 10);
  assert.equal(next[0].recoverableWeight, 22.95);
  assert.equal(next[0].residualWeight, 2.55);
  assert.equal(next[0].processedAt, now);
});

test('rejects unknown or processed records, duplicate IDs and bad timestamps', () => {
  const r = E.register([], input, '1', now);

  assert.throws(() => E.process(r, 'missing', now));
  assert.throws(() => E.process(E.process(r, '1', now), '1', now));
  assert.throws(
    () => E.register(r, {...input, batch: 'RB-102'}, '1', now),
    /ID/
  );
  assert.throws(() => E.register([], input, '1', 'invalid'), /timestamp/);
});

test('filters pending and processed batches without altering totals', () => {
  const r = E.register(
    E.process(E.register([], input, '1', now), '1', now),
    {...input, batch: 'RB-102', weight: '10.25'},
    '2',
    now
  );

  assert.equal(E.filter(r, 'processed').length, 1);
  assert.equal(E.filter(r, 'pending').length, 1);
  assert.equal(E.filter(r, 'all').length, 2);

  assert.deepEqual(E.totals(r), {
    total: 2,
    pending: 1,
    processed: 1,
    weight: 35.75
  });
});

// V2-specific tests

test('calculates 0 percent contamination', () => {
  const r = E.register(
    [], {...input, weight: '20', contamination: '0'}, '1', now
  )[0];

  assert.equal(r.recoverableWeight, 20);
  assert.equal(r.residualWeight, 0);
});

test('calculates 10 percent contamination', () => {
  const r = E.register(
    [], {...input, weight: '20', contamination: '10'}, '1', now
  )[0];

  assert.equal(r.recoverableWeight, 18);
  assert.equal(r.residualWeight, 2);
});

test('calculates 100 percent contamination', () => {
  const r = E.register(
    [], {...input, weight: '20', contamination: '100'}, '1', now
  )[0];

  assert.equal(r.recoverableWeight, 0);
  assert.equal(r.residualWeight, 20);
});

test('uses half-up rounding to two decimal places', () => {
  const r = E.register(
    [], {...input, weight: '1.01', contamination: '50'}, '1', now
  )[0];

  assert.equal(r.recoverableWeight, 0.51);
  assert.equal(r.residualWeight, 0.50);
});

test('rejects missing, fractional and out-of-range contamination', () => {
  for (const contamination of [
    '', '1.5', '-1', '101', 'NaN', 'abc', '1e1'
  ]) {
    assert.throws(
      () => E.register(
        [], {...input, contamination}, '1', now
      ),
      /contamination/
    );
  }

  assert.throws(
    () => E.register(
      [], {...input, contamination: undefined}, '1', now
    ),
    /contamination/
  );
});

test('accepts contamination boundary values', () => {
  for (const contamination of ['0', '100']) {
    assert.equal(
      E.register(
        [], {...input, contamination}, '1', now
      )[0].contamination,
      Number(contamination)
    );
  }
});

test('preserves V1 records without inventing contamination data', () => {
  const v1Record = {
    id: 'old-1',
    batch: 'RB-099',
    material: 'Paper',
    weight: 12.5,
    createdAt: now,
    status: 'pending'
  };

  const records = [v1Record];
  const next = E.register(records, input, 'new-1', now);

  assert.equal(next.length, 2);
  assert.equal(next[0].batch, 'RB-099');
  assert.equal(next[0].weight, 12.5);
  assert.equal(next[0].contamination, undefined);
  assert.equal(next[0].recoverableWeight, undefined);
  assert.equal(next[0].residualWeight, undefined);
  assert.equal(next[1].contamination, 10);
});
