// 发布工具将审阅过的种子表作为 JSON 字面量嵌入，查询时无需数据库或外部调用。
function handler(req) {
  const cards = __CARDS__
  const revision = '__REVISION__'
  const query = req.query || {}
  const allowed = ['category', 'muscle', 'q']
  for (const key of Object.keys(query)) {
    if (!allowed.includes(key) || typeof query[key] !== 'string' || query[key].length > 64) {
      return { revision, error: 'invalid_query' }
    }
  }
  const category = (query.category || '').trim()
  const muscle = (query.muscle || '').trim()
  const q = (query.q || '').trim().toLowerCase()
  const items = cards.filter(card =>
    (!category || card.category === category) &&
    (!muscle || card.muscles.includes(muscle)) &&
    (!q || card.title.toLowerCase().includes(q) || card.summary.toLowerCase().includes(q))
  )
  return { revision, items }
}
