// kl-push entry (wrangler.toml main). Kept tiny: only this file imports 'cloudflare:workers', so the node tests can
// import worker.js / outbox.js / events.js directly.
//   default      = worker.js (cron + /test + /admin-test, unchanged)
//   PushOutbox   = the Outbox Durable Object (outbox.js)
//   PushEvents   = named entrypoint for the kl-challenge service binding (RPC only, never public HTTP)
import { WorkerEntrypoint } from 'cloudflare:workers';
import worker from './worker.js';
import { challengeFinished } from './events.js';

export { PushOutbox } from './outbox.js';

export class PushEvents extends WorkerEntrypoint {
  /** kl-challenge /score, when the finisher is not the creator. Answers {ok, ...}; never throws. */
  async challengeFinished(evt) {
    return challengeFinished(this.env, evt);
  }
  async fetch() {
    return new Response('not found', { status: 404 });
  }
}

export default worker;
