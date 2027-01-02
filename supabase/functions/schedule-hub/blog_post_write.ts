// blog_post_write.ts — blog.update_post / blog.publish_post が blog_posts を
// 更新したあと、対象の行が実際に更新されたかを判定する。
//
// PostgREST の update は対象が 0 行でもエラーを返さない (別画面で削除された
// 記事など)。そのまま success を返すと、クライアントは保存できたと表示し
// 未保存の変更 (見出し画像など) を捨ててしまう。update に .select("id") を
// 付けて返ってきた行数で判定する。

/** .select("id") 付き update の結果から、更新された行数を返す。 */
export function updatedRowCount(rows: unknown): number {
  return Array.isArray(rows) ? rows.length : 0;
}

export type BlogUpdateOutcome = {
  status: number;
  body: Record<string, unknown>;
};

/** blog.update_post の応答。1 行だけ更新できたときだけ success。 */
export function blogUpdateOutcome(
  rows: unknown,
  error: { message: string } | null,
): BlogUpdateOutcome {
  if (error) return { status: 500, body: { error: error.message } };
  const updated = updatedRowCount(rows);
  if (updated === 0) {
    return {
      status: 404,
      body: {
        error: "Post not found (it may have been deleted)",
        error_code: "post_not_updated",
        updated: 0,
      },
    };
  }
  return { status: 200, body: { success: true, updated } };
}

/**
 * blog.publish_post で status='posted' への更新が効かなかったとき、公式ブログ
 * (app) の成功を取り消す。app は「この行が posted になること」そのものなので、
 * 行が更新されなければ公開されていない。外部 (Qiita / dev.to) の結果は
 * 既に投稿済みなのでそのまま残す。
 */
export function applyPublishStatusUpdate(
  results: Record<string, unknown>,
  statusUpdated: boolean,
): Record<string, unknown> {
  if (statusUpdated) return results;
  const app = results.app as { ok?: boolean } | undefined;
  if (!app?.ok) return results;
  return {
    ...results,
    app: {
      ok: false,
      error: "blog_posts row was not updated to posted (deleted?)",
    },
  };
}
