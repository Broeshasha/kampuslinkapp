// Screenshots page: the real app.js with the DEMO fixture. ?gate=login | not_admin shows the gates.
import { startEagle } from '../app.js';
import { fakeServer, fakeAuth, demoCdn, NOT_ADMIN } from './fixture.js';

const gate = new URLSearchParams(location.search).get('gate');
startEagle({
  root: document.getElementById('app'),
  api: fakeServer(gate === 'not_admin' ? { god_today: NOT_ADMIN } : {}),
  auth: fakeAuth(gate === 'login' ? null : { user: { email: 'founder@example.test' } }),
  cdn: async () => demoCdn(),
});
