import { expect, test, type Page } from '@playwright/test';
import type { PlayerRow, RoomRow } from '../../lib/realtime/useRoom';
import { joinWizard } from './wizard';

const code = 'DEMO01';
const roomId = '00000000-0000-4000-8000-000000000001';
const alice: PlayerRow = {
  id: '00000000-0000-4000-8000-000000000002', room_id: roomId, name: 'Alice',
  is_host: true, is_active: true, seat_index: null, created_at: '2026-01-01T10:00:00Z',
};
const bob: PlayerRow = {
  ...alice, id: '00000000-0000-4000-8000-000000000003', name: 'Bob',
  is_host: false, created_at: '2026-01-01T10:01:00Z',
};
const room: RoomRow = {
  id: roomId, code, host_id: alice.id, status: 'lobby', phase: 'lobby', current_round: 0,
  round_count: 3, phase_started_at: null, phase_duration_seconds: 300, prompts_enabled: false,
};

async function fixture(page: Page, viewer: PlayerRow, roster: PlayerRow[]) {
  // Only test the HTTP snapshot. The database-backed game tests exercise live updates.
  await page.routeWebSocket(/\/realtime\/v1\/websocket/, () => {});
  await page.route('**/api/me', route => route.fulfill({ status: 401, json: { error: 'no session' } }));
  await page.route(`**/api/rooms/${code}/me`, route => route.fulfill({
    json: { playerId: viewer.id, roomId, seatIndex: null, isHost: viewer.is_host },
  }));
  await page.route(viewer.is_host ? '**/api/rooms' : `**/api/rooms/${code}/join`, route => {
    expect(route.request().method()).toBe('POST');
    expect(route.request().postDataJSON()).toEqual(viewer.is_host
      ? { name: viewer.name, roundCount: 3 } : { name: viewer.name });
    return route.fulfill({ json: { roomId, code, playerId: viewer.id, ...(!viewer.is_host && { hostId: alice.id }) } });
  });
  await page.route('**/rest/v1/**', route => {
    const { pathname, searchParams: q } = new URL(route.request().url());
    // GET .maybeSingle() requests JSON row arrays, then unwraps zero/one row in the client.
    let rows: unknown[] = [];
    if (pathname.endsWith('/rooms') && q.get('code') === `eq.${code}` && q.get('select') === 'id') rows = [{ id: roomId }];
    if (pathname.endsWith('/rooms') && q.get('id') === `eq.${roomId}`) rows = [room];
    if (pathname.endsWith('/players') && q.get('room_id') === `eq.${roomId}`) rows = roster;
    return route.fulfill({ json: rows });
  });
}

test('host sees the roster, real settings and a two-player Start threshold', async ({ page }) => {
  const roster = [alice];
  await fixture(page, alice, roster);
  await joinWizard(page, 'Alice', { create: true });

  const hostRow = page.getByRole('listitem').filter({ hasText: 'Alice' });
  await expect(hostRow.getByText('host', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: /Start game/ })).toBeDisabled();
  await expect(page.getByRole('heading', { name: 'Game settings' })).toBeVisible();
  await expect(page.getByRole('button', { name: /free write/ })).toHaveAttribute('aria-pressed', 'true');
  await expect(page.getByRole('radio', { name: /relaxed/ })).toBeChecked();
  await expect(page.getByRole('checkbox')).toHaveCount(0);
  await expect(page.getByText(/AI judge|Languages/i)).toHaveCount(0);

  const settings = `**/api/rooms/${code}/settings`;
  await page.route(settings, route => route.fulfill({ status: 204 }));
  for (const [control, body] of [
    [page.getByRole('button', { name: /With prompts/ }), { promptsEnabled: true }],
    [page.getByText('90s · sprint', { exact: true }), { phaseDurationSeconds: 90 }],
  ] as const) {
    const [request] = await Promise.all([page.waitForRequest(settings), control.click()]);
    expect(request.method()).toBe('PATCH');
    expect(request.postDataJSON()).toEqual(body);
  }

  roster.push(bob);
  await page.reload();
  await expect(page.getByRole('listitem').filter({ hasText: 'Bob' }).getByRole('button', { name: 'Kick' })).toBeVisible();
  await expect(page.getByRole('button', { name: /Start game/ })).toBeEnabled();
});

test('a guest joins by code and sees the roster without host controls', async ({ page }) => {
  await fixture(page, bob, [alice, bob]);
  await joinWizard(page, 'Bob', { join: code });
  await expect(page.getByRole('listitem').filter({ hasText: 'Alice' }).getByText('host')).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: 'Bob' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Leave room' })).toBeEnabled();
  await expect(page.getByRole('button', { name: /Start game/ })).toBeDisabled();
  await expect(page.getByRole('heading', { name: 'Game settings' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: /Kick|End room/ })).toHaveCount(0);
});
