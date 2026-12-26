# Automatic posting: what the official pages say (read on 26 December 2026)

"Page date" = the date printed on the page. "none" = the page shows no date.

## YouTube
| Fact | Page | Page date |
|---|---|---|
| Uploads from unverified projects are no longer forced to private (change of 2 Nov 2026). No audit needed inside the normal quota | https://developers.google.com/youtube/v3/revision_history , https://developers.google.com/youtube/v3/guides/quota_and_compliance_audits | 21 Dec, 23 Nov 2026 |
| 100 uploads a day, 1 unit each, in their own quota; 10,000 units a day for the rest; reset at midnight Pacific time | https://developers.google.com/youtube/v3/determine_quota_cost | 3 Dec 2026 |
| Upload in parts, 308 = go on, retry on 500/502/503/504 | https://developers.google.com/youtube/v3/guides/using_resumable_upload_protocol | 3 Dec 2026 |
| Title at most 100 characters, description 5,000, no `<` or `>` | https://developers.google.com/youtube/v3/docs/videos | 3 Dec 2026 |
| Consent screen in "Testing": the key dies after 7 days. Key unused for 6 months: it dies | https://developers.google.com/identity/protocols/oauth2 | 19 Nov 2026 |
| "Personal mode" (only your own Google account) or under 100 users: no Google verification needed | https://support.google.com/cloud/answer/13464323 | none |
| Personal mode has no 7-day end for the key and no user limit; only the Google account that made the project can use it | https://support.google.com/cloud/answer/15549945 | none |
| Upright or square, up to 3 minutes = a Short | https://support.google.com/youtube/answer/15424877 | none |
| Links in Shorts descriptions cannot be clicked | https://support.google.com/youtube/answer/13748639 | none |
| `containsSyntheticMedia` = REALISTIC altered or synthetic content | https://developers.google.com/youtube/v3/docs/videos , https://support.google.com/youtube/answer/14328491 | 3 Dec 2026, none |
| "Made for kids" = aimed at children; in the US a child is under 13; content for teens or older = not made for kids | https://support.google.com/youtube/answer/9528076 | none |

## Facebook + Instagram
| Fact | Page | Page date |
|---|---|---|
| An app used only by people with a role on it needs no App Review (Standard Access is automatic) | https://developers.facebook.com/docs/graph-api/overview/access-levels/ , https://developers.facebook.com/docs/resp-plat-initiatives/individual-processes/app-review | none |
| Posts made while the app is in Development mode are seen only by people with a role on the app. Another line says to go Live only after App Review. The pages disagree | https://developers.facebook.com/docs/development/build-and-test/app-modes/ | none |
| Page Reels: start, upload, finish; 3 to 90 s, 9:16; 30 API posts per 24 h; `pages_show_list`, `pages_read_engagement`, `pages_manage_posts` | https://developers.facebook.com/docs/video-api/guides/reels-publishing/ | none (v27.0) |
| `is_ai_generated` exists for both | https://developers.facebook.com/docs/graph-api/reference/page/video_reels/ , https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media/ | none |
| Instagram: professional account; `instagram_basic`, `instagram_content_publish`, `pages_read_engagement`; direct file upload only with Facebook Login for Business; 100 posts per 24 h (another line says 50 for carousels); a container ends after 24 h | https://developers.facebook.com/docs/instagram-platform/content-publishing/ | none |
| Caption at most 2,200 characters, 30 hashtags | the Instagram media page above | none |
| A long-lived user token lasts about 60 days; a Page token made from it has no end date but can be cancelled | https://developers.facebook.com/docs/facebook-login/guides/access-tokens/get-long-lived/ | none |
| `expires_at` and `data_access_expires_at` give the real dates | https://developers.facebook.com/docs/graph-api/reference/debug_token/ | none |

## TikTok
| Fact | Page | Page date |
|---|---|---|
| "Apps must not be for private or personal use." | https://developers.tiktok.com/doc/app-review-guidelines | none |
| "Not acceptable: A utility tool to help upload contents to the account(s) you or your team manages." No brand name or logo on the content. (Written for Direct Post; drafts are not named) | https://developers.tiktok.com/doc/content-sharing-guidelines | 30 Nov 2026 |
| No access to the APIs before the app is approved; review takes several days to two weeks | https://developers.tiktok.com/doc/getting-started-faq | 30 Nov 2026 |
| Draft upload needs approval for `video.upload` | https://developers.tiktok.com/doc/content-posting-api-get-started-upload-content | none |
| Sandbox (your own accounts, no review) is for trying; it has no "Content Posting API for public videos". Drafts are not named | https://developers.tiktok.com/doc/add-a-sandbox | none |
| At most 5 drafts not yet posted per 24 h, 6 requests a minute; no caption can be sent with a draft | https://developers.tiktok.com/doc/content-posting-api-reference-upload-video | none |
| Access key 2 hours, renewal key 180 days, and it changes at each renewal | https://developers.tiktok.com/doc/oauth-user-access-token-management | none |

**Decision, 26 December 2026:** nothing is built for TikTok. We never describe the app to a platform as something it is not.

## Instagram login without a Facebook Page (read 27 Dec 2026)
| Point | Page |
|---|---|
| Login address, scopes `instagram_business_basic`, `instagram_business_content_publish`, code to key, 60-day key | https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/business-login |
| Renewal: key at least 24 h old, not ended, gives 60 more days | https://developers.facebook.com/docs/instagram-platform/reference/refresh_access_token |
| `upload_type=resumable` only for Facebook Login; here `video_url`; `is_ai_generated` exists; 100 posts in 24 h | https://developers.facebook.com/docs/instagram-platform/content-publishing |
| Own account only: Standard Access is enough | https://developers.facebook.com/docs/instagram-platform/overview |

Not on these pages: whether `https://localhost/` is accepted as redirect address, how to accept a tester invitation, whether posts of an app in development are public.
Check the last one on the first post, from another account.
