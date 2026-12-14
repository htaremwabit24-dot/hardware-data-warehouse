// GET /api/version -> deployed service identity (no database access).
// Lets operators confirm which release Vercel is serving after a deploy.
const pkg = require('../package.json');

module.exports = async (req, res) => {
  res.setHeader('Content-Type', 'application/json');
  res.setHeader('Cache-Control', 'public, s-maxage=60, stale-while-revalidate=120');
  if (req.method && req.method !== 'GET') {
    return res.status(405).json({ ok: false, error: 'GET required' });
  }
  res.status(200).json({
    ok: true,
    name: pkg.name,
    version: pkg.version,
    description: pkg.description,
    checked_at: new Date().toISOString(),
  });
};
