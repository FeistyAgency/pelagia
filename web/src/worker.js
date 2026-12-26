// Serves the page, and keeps one shared copy of the forecast so ten thousand visitors cost Open-Meteo one request.
const at = 'latitude=-8.815&longitude=115.075&timeformat=unixtime&forecast_days=3&past_days=1&hourly=';
const FEEDS = {
  marine: 'https://marine-api.open-meteo.com/v1/marine?' + at + 'wind_wave_height,wind_wave_period,swell_wave_height,swell_wave_period,swell_wave_direction,secondary_swell_wave_height,secondary_swell_wave_period,secondary_swell_wave_direction,sea_surface_temperature',
  weather: 'https://api.open-meteo.com/v1/forecast?' + at + 'wind_speed_10m,wind_direction_10m,cloud_cover_low,cloud_cover_mid,cloud_cover_high,precipitation,pressure_msl,temperature_2m,visibility,weather_code&wind_speed_unit=ms',
};
export default {
  async fetch(req, env, ctx) {
    const url = new URL(req.url), feed = FEEDS[url.pathname.replace(/^\/api\//, '')];
    if (url.pathname === '/') { const page = await env.ASSETS.fetch(req); return page.ok && page.body ? new Response((await page.text()).replaceAll('__ORIGIN__', url.origin), page) : page; }
    if (!feed) return env.ASSETS.fetch(req);
    const cache = globalThis.caches?.default, key = new Request(url.origin + url.pathname); const hit = await cache?.match(key); if (hit) return hit;
    const r = await fetch(feed, { cf: { cacheTtl: 1800, cacheEverything: true } }); if (!r.ok) return new Response('forecast unavailable', { status: 502 });
    const out = new Response(r.body, { headers: { 'content-type': 'application/json', 'cache-control': 'public, max-age=1800' } }); ctx.waitUntil(cache?.put(key, out.clone())); return out;
  },
};
