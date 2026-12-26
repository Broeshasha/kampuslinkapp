// The ONE door to the bucket. kl-live-private also holds the Night Battle answers (live/...), so kl-media may only touch
// keys that start with social/ : every read, write and delete goes through here and is refused (error) otherwise.
export const PREFIX = 'social/';
const KEY = /^social\/(notes|desk)\/[0-9a-f-]{36}\/[0-9a-f-]{36}(_t)?\.jpg$/;

export const okKey = (key) => typeof key === 'string' && key.startsWith(PREFIX) && KEY.test(key);
export const thumbKey = (key) => key.replace(/\.jpg$/, '_t.jpg');

const guard = (key) => {
  if (!okKey(key)) throw new Error('key refused');   // never print the key
  return key;
};

export const store = (env) => ({
  get: async (key) => env.MEDIA.get(guard(key)),
  put: async (key, bytes, meta) => env.MEDIA.put(guard(key), bytes, meta),
  delete: async (keys) => env.MEDIA.delete(keys.map(guard)),   // one wrong key = nothing is deleted
});
