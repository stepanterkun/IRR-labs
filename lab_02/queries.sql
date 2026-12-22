-- GoogleSQL, проект wikiqa-lab-02 (при повторении в другом проекте замените Project ID).

-- Проверка 0: контроль числа строк и вопросов
SELECT COUNT(*) AS rows_count, COUNT(DISTINCT question_id) AS questions,
       SUM(label) AS positives,
       COUNT(DISTINCT IF(label = 1, question_id, NULL)) AS questions_with_answer
FROM `wikiqa-lab-02.text_ranking.wikiqa_scores`;

-- Запрос A: NDCG@5 для BM25 варианта 11
WITH ranked AS (
  SELECT question_id, label,
         ROW_NUMBER() OVER (PARTITION BY question_id ORDER BY score_bm25_variant DESC, cand_order) AS pos,
         ROW_NUMBER() OVER (PARTITION BY question_id ORDER BY label DESC, cand_order) AS ideal_pos
  FROM `wikiqa-lab-02.text_ranking.wikiqa_scores`
), per_query AS (
  SELECT question_id,
         SUM(IF(pos <= 5, (POW(2, label) - 1) / LOG(pos + 1, 2), 0)) AS dcg,
         SUM(IF(ideal_pos <= 5, (POW(2, label) - 1) / LOG(ideal_pos + 1, 2), 0)) AS idcg
  FROM ranked
  GROUP BY question_id
)
SELECT COUNT(*) AS queries, AVG(dcg) AS mean_dcg, AVG(dcg / idcg) AS mean_ndcg
FROM per_query
WHERE idcg > 0;

-- Запрос B: одновременно четыре метода и два значения k
WITH long AS (
  SELECT question_id, cand_order, label, method, score
  FROM `wikiqa-lab-02.text_ranking.wikiqa_scores`
  UNPIVOT (score FOR method IN (
    score_overlap, score_tfidf, score_bm25_default, score_bm25_variant
  ))
), ranked AS (
  SELECT method, question_id, label,
         ROW_NUMBER() OVER (PARTITION BY method, question_id ORDER BY score DESC, cand_order) AS pos,
         ROW_NUMBER() OVER (PARTITION BY method, question_id ORDER BY label DESC, cand_order) AS ideal_pos
  FROM long
), per_query AS (
  SELECT method, question_id, k_value AS k,
         SUM(IF(pos <= k_value, (POW(2, label) - 1) / LOG(pos + 1, 2), 0)) AS dcg,
         SUM(IF(ideal_pos <= k_value, (POW(2, label) - 1) / LOG(ideal_pos + 1, 2), 0)) AS idcg
  FROM ranked
  CROSS JOIN UNNEST([5, 10]) AS k_value
  GROUP BY method, question_id, k_value
)
SELECT method, k, COUNT(*) AS queries, AVG(dcg) AS mean_dcg, AVG(dcg / idcg) AS mean_ndcg
FROM per_query
WHERE idcg > 0
GROUP BY method, k
ORDER BY k, mean_ndcg DESC;

-- Запрос C (по желанию, проверен локально): топ-10 расхождений на NDCG@5
WITH long AS (
  SELECT question_id, cand_order, label, method, score
  FROM `wikiqa-lab-02.text_ranking.wikiqa_scores`
  UNPIVOT (score FOR method IN (score_tfidf, score_bm25_variant))
), ranked AS (
  SELECT method, question_id, label,
         ROW_NUMBER() OVER (PARTITION BY method, question_id ORDER BY score DESC, cand_order) AS pos,
         ROW_NUMBER() OVER (PARTITION BY method, question_id ORDER BY label DESC, cand_order) AS ideal_pos
  FROM long
), per_query AS (
  SELECT method, question_id,
         SUM(IF(pos <= 5, (POW(2, label) - 1) / LOG(pos + 1, 2), 0)) AS dcg,
         SUM(IF(ideal_pos <= 5, (POW(2, label) - 1) / LOG(ideal_pos + 1, 2), 0)) AS idcg
  FROM ranked
  GROUP BY method, question_id
), ndcg AS (
  SELECT question_id,
         MAX(IF(method = 'score_tfidf', dcg / idcg, NULL)) AS ndcg_tfidf,
         MAX(IF(method = 'score_bm25_variant', dcg / idcg, NULL)) AS ndcg_bm25
  FROM per_query
  WHERE idcg > 0
  GROUP BY question_id
)
SELECT question_id, ndcg_tfidf, ndcg_bm25, ndcg_bm25 - ndcg_tfidf AS delta
FROM ndcg
ORDER BY ABS(delta) DESC, question_id
LIMIT 10;
