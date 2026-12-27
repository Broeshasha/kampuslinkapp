"""python -m unittest test_watch   (fake answers only: no internet, no key)"""
import datetime as dt
import json
import unittest

import watch as W

TODAY = dt.date(2027, 1, 10)
ENV = {'CLOUDFLARE_ACCOUNT_ID': 'acc', 'KAMPUS_SITE_TOKEN': 'SECRETGH', 'CLOUDFLARE_API_TOKEN': 'SECRETCF', 'FB_PAGE_TOKEN': 'SECRETFB',
       'BRAIN_R2_ACCESS_KEY_ID': 'id', 'BRAIN_R2_SECRET': 'SECRETR2', 'GEMINI_API_KEY': 'SECRETGEM', 'SUPABASE_URL': 'https://db.test/',
       'SUPABASE_SECRET_KEY': 'sb_secret_SECRETDB', 'YT_CLIENT_ID': 'c', 'YT_CLIENT_SECRET': 'SECRETYT', 'YT_REFRESH_TOKEN': 'SECRETYR'}


class Store:
    def __init__(self):
        self.d = {}

    def get(self, k):
        return self.d.get(k)

    def put(self, k, v):
        self.d[k] = v


class Bucket:
    why = ''

    def __init__(self, *a, **k):
        assert k.get('read_only')

    def get(self, key):
        if self.why:
            raise W.r2.R2Error(self.why)


class Net:
    """The outside world. Change the fields, then ask."""

    def __init__(self):
        self.gh, self.cf, self.fb = '2027-06-01 04:30:00 UTC', '2027-06-01T00:00:00Z', {'is_valid': True, 'expires_at': 0, 'data_access_expires_at': 0}
        self.domain, self.play, self.build, self.offers = '2027-06-06T14:49:24Z', '1.4.3', 6, [74, 75, 76]
        self.rel, self.d5, self.db = {i: 'live' for i in W.LP_NEW}, 200, 200
        self.rel[3028] = 'draft'
        self.over = {}

    def __call__(self, url, headers=None, body=None, redirect=False):
        for part, answer in self.over.items():
            if part in url:
                return answer
        j = json.dumps
        if 'api.github.com' in url:
            return 200, {'github-authentication-token-expiration': self.gh} if self.gh else {}, '{}'
        if 'cloudflare.com' in url:
            return 200, {}, j({'result': {'status': 'active', **({'expires_on': self.cf} if self.cf else {})}})
        if 'debug_token' in url:
            return 200, {}, j({'data': self.fb})
        if 'oauth2.googleapis' in url:
            return 200, {}, j({'access_token': 'x'})
        if 'generativelanguage' in url:
            return 200, {}, '{}'
        if 'rdap' in url:
            return 200, {}, j({'events': [{'eventAction': 'expiration', 'eventDate': self.domain}]})
        if 'play.google' in url:
            assert redirect
            return 200, {}, f'x[[["{self.play}"]]y' if self.play else 'x'
        if '/v1/daily5/' in url:
            return self.d5, {}, ''
        if 'app_config?select=key&limit' in url:
            return self.db, {}, '[]'
        assert headers['apikey'] == 'sb_secret_SECRETDB' and 'authorization' not in headers
        if 'app_config' in url:
            only = {'mtm': [], **({'ge': []} if 77 in self.offers else {}), **({'lp': []} if 78 in self.offers else {})}
            return self.db, {}, j([{'key': 'latest_build', 'value': self.build}, {'key': 'daily5_only_subjects', 'value': only}])
        if 'kl_offers' in url:
            return self.db, {}, j([{'speciality_id': s, 'year': '3AS', 'enabled': True} for s in self.offers] + [{'speciality_id': 78, 'year': 'L1', 'enabled': True}])
        if 'kl_module_links' in url:
            return self.db, {}, j([{'speciality_id': 77, 'module_id': i} for i in (3005, 3007, 3008, 3009, 3020)] + [{'speciality_id': 78, 'module_id': i} for i in (3005, 3007, 3009)])
        if 'content_v2_releases' in url:
            return self.db, {}, j([{'module_id': i, 'state': s, 'rev': 5, 'cdn_rev': 5 if s == 'live' else None} for i, s in self.rel.items()])
        raise AssertionError(url)


class Base(unittest.TestCase):
    def setUp(self):
        self.net, self.store, self.out, Bucket.why = Net(), Store(), [], ''

    def go(self, day=TODAY, env=None, ok=True, **k):
        self.out.clear()

        def say(t):
            self.out.append(t)
            return ok
        line = W.run({**ENV, **(env or {})}, self.store, say, day, self.net, Bucket, **k)
        for t in [line, *self.out]:
            self.assertNotIn('SECRET', t.replace('SUPABASE_SECRET_KEY', ''))
        return line

    def said(self, what):
        return [t for t in self.out if what in t]


class Keys(Base):
    def test_all_good_is_quiet_after_the_first_list(self):
        line = self.go()
        self.assertIn(' 0 do not, 0 not checked, 0 messages', line)
        self.assertEqual(len(self.said('Your keys today')), 1)
        self.go(TODAY + dt.timedelta(days=1))
        self.assertEqual(self.out, [])
        self.go(dt.date(2027, 2, 1))
        self.assertEqual(len(self.said('Your keys today')), 1)  # once a month

    def test_every_day_of_the_last_week_once_a_day(self):
        self.net.gh = '2027-01-17 04:30:00 UTC'
        for back, n in ((1, 0), (0, 1)):
            self.go(TODAY - dt.timedelta(days=back))
            self.assertEqual(len(self.said('KAMPUS_SITE_TOKEN ends')), n)
        self.go()
        self.assertEqual(self.said('ends in'), [])  # same day, second run
        self.go(TODAY + dt.timedelta(days=2))
        self.assertIn('ends in 5 days (17 January 2027). It stops: the weekly marketing pack', self.out[0])

    def test_lost_telegram_message_comes_again(self):
        self.net.cf = '2027-01-12T00:00:00Z'
        self.go(ok=False)
        self.go()
        self.assertEqual(len(self.said('CLOUDFLARE_API_TOKEN ends in 2 days')), 1)

    def test_dead_keys(self):
        self.net.over = {'api.github.com': (401, {}, ''), 'cloudflare.com': (401, {}, ''), 'generativelanguage': (400, {}, 'API_KEY_INVALID'),
                         'oauth2': (400, {}, '{"error":"invalid_grant"}'), 'debug_token': (200, {}, '{"data":{"is_valid":false}}')}
        Bucket.why = 'R2 read failed (HTTP 403)'
        line = self.go()
        self.assertIn('6 do not', line)
        for n in ('KAMPUS_SITE_TOKEN', 'CLOUDFLARE_API_TOKEN', 'GEMINI_API_KEY', 'YOUTUBE', 'META', 'BRAIN_R2'):
            self.assertIn(f'The key {n} does not work any more', self.out[0])
            self.assertNotIn(n, line)

    def test_cloudflare_key_of_the_account(self):
        self.net.over = {'user/tokens': (401, {}, '')}
        self.assertEqual(W.cloudflare_key('x', self.net, 'acc'), (W.OK, dt.date(2027, 6, 1)))
        self.assertEqual(W.cloudflare_key('x', self.net), (W.DEAD, None))

    def test_no_internet_is_not_a_dead_key(self):
        self.net.over = {'': (0, {}, '')}
        Bucket.why = 'R2 read failed (URLError)'
        line = self.go()
        self.assertIn('0 work, 0 do not', line)
        self.assertEqual(self.said('does not work'), [])

    def test_meta_without_debug_token(self):
        self.net.over = {'debug_token': (400, {}, '{}'), '/me?': (400, {}, '{"error":{"code":190}}')}
        self.assertEqual(W.meta_key('x', self.net), (W.DEAD, None))
        self.net.over['/me?'] = (200, {}, '{"id":"1"}')
        self.assertEqual(W.meta_key('x', self.net), (W.OK, None))
        self.net.over = {}
        self.net.fb = {'is_valid': True, 'expires_at': 0, 'data_access_expires_at': 1800000000}
        self.assertEqual(W.meta_key('x', self.net)[1], dt.date(2027, 1, 15))

    def test_domain_starts_earlier(self):
        self.net.domain = '2027-02-14T14:49:24Z'
        self.go()
        self.assertIn('The domain ends in 35 days (14 February 2027). It stops: kampus-link.com', self.out[0])
        self.go(TODAY + dt.timedelta(days=1))
        self.assertEqual(self.said('The domain'), [])

    def test_dates_by_hand(self):
        self.go(env={'KEY_DATES': 'brain_r2=2027-01-13; SIGNING=2027-01-11, broken, X=2027-99-99'})
        self.assertIn('The key BRAIN_R2 ends in 3 days', self.out[0])
        self.assertIn('The key SIGNING ends in 1 days', self.out[0])
        self.assertNotIn('broken', self.out[0])


class Release(Base):
    def step(self, day=TODAY):
        line = self.go(day)
        return line.rsplit('release step: ', 1)[1], (self.said('Release 1.4.3') or [''])[0]

    def test_the_whole_way(self):
        d = lambda n: TODAY + dt.timedelta(days=n)  # noqa: E731
        self.net.play = '1.4.2'
        self.assertEqual(self.step()[0], 'wait')
        self.assertEqual(self.step(d(5)), ('wait', ''))       # said once
        self.net.play = '1.4.3'
        s, t = self.step(d(6))
        self.assertEqual(s, 'card')
        self.assertIn("('latest_build', '23'::jsonb)", t)
        self.assertIn('100 %', t)
        self.assertEqual(self.step(d(7))[1], '')
        self.assertIn('STEP 1', self.step(d(9))[1])           # again after 3 days
        self.net.build = 23
        s, t = self.step(d(10))
        self.assertEqual(s, 'ge')
        self.assertIn('step 1 is done', t)
        self.assertIn('229_GE_OPEN.sql', t)
        self.assertIn('230_TEST_GE_OPEN', t)
        self.net.offers.append(77)
        s, t = self.step(d(11))
        self.assertEqual(s, 'lp')
        self.assertIn('Daily 5 list: yes', t)
        self.assertIn('yes of the advisor', t)
        self.assertIn('272_LP_OPEN.sql', t)
        self.net.offers.append(78)
        s, t = self.step(d(12))
        self.assertEqual(s, 'done')
        self.assertIn('Islamic sciences hidden: yes', t)
        self.assertEqual(self.step(d(30))[1], '')             # never again

    def test_lp_blocked(self):
        self.net.build, self.net.offers = 23, [77]
        self.net.rel[3026] = 'draft'
        s, t = self.step()
        self.assertEqual(s, 'lp blocked')
        self.assertNotIn('272_LP_OPEN', t)
        self.net.rel[3026], self.net.rel[3028] = 'live', 'live'
        self.assertEqual(self.step(TODAY + dt.timedelta(days=1))[0], 'lp blocked')

    def test_ge_blocked_without_daily5(self):
        self.net.build, self.net.d5 = 23, 404
        s, t = self.step()
        self.assertEqual(s, 'ge blocked')
        self.assertNotIn('229_GE_OPEN', t)

    def test_no_database_says_nothing(self):
        self.net.db = 500
        self.assertEqual(self.step(), ('database did not answer', ''))

    def test_l1_offer_of_78_is_not_lp(self):
        self.assertFalse(W.facts(ENV, TODAY, self.net)['lp_open'])

    def test_all_says_it_again(self):
        self.go()
        self.go(everything=True)
        self.assertEqual(len(self.said('Your keys today')) + len(self.said('Release 1.4.3')), 2)


if __name__ == '__main__':
    unittest.main()
