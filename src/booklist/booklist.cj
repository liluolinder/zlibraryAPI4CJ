package zlibraryAPI4CJ.booklist

import std.collection.*
import zlibraryAPI4CJ.core.*
import zlibraryAPI4CJ.model.*

/**
 * 书单相关接口（静态函数，第一个参数是 `ZlibClient`）。
 *
 * 这些端点来自网站前端的 papi（eapi 没有书单接口），响应形状与 eapi
 * 一样是 JSON，但根上有自己的字段（`readlists` / `booksGrouped`）。
 */
public class BooklistApi {
    /**
     * 公开书单列表。
     *
     * 接口：`GET /papi/booklist/get-page/{page}?order=…&searchQuery=…&color=…&access=…`
     *
     * @param page 页码（从 1 开始）
     * @param order 排序：`popular`（最受欢迎）/ `date_created`（新品） / `date_updated`（最新更新）/`bestmatch`（最吻合）
     * @param searchQuery 搜索关键词；空串表示不按关键词过滤
     * @param color 配色筛选（`all` 或具体颜色编号）
     * @param access `public`（默认）/ `private`（需登录）
     * @return 书单列表页（含作者信息与预览书籍）
     */
    public static func list(client: ZlibClient, page!: Int64 = 1,
        order!: String = "popular", searchQuery!: String = "",
        color!: ?String = None, access!: ?String = None): BooklistPage {
        let query = ArrayList<(String, String)>()
        query.add(("order", order))
        query.add(("searchQuery", searchQuery))
        if (let Some(value) <- color) {
            query.add(("color", value))
        }
        if (let Some(value) <- access) {
            query.add(("access", value))
        }
        let root = client.getPapiJson("/booklist/get-page/${page}", query: query.toArray())
        BooklistPage.fromRoot(root)
    }

    /**
     * 我的书单（需要登录）。
     *
     * 等价于 `list(..., access: "private")`；未登录时服务端通常返回空列表
     * 或 `success=0`（客户端会抛 `ZlibError`）。
     */
    public static func my(client: ZlibClient, page!: Int64 = 1,
        order!: String = "popular", searchQuery!: String = ""): BooklistPage {
        list(client, page: page, order: order, searchQuery: searchQuery,
            color: None<String>, access: Some("private"))
    }

    /**
     * 某个书单里的书。
     *
     * 接口：`POST /papi/booklist/{readlistId}/get-books/{page}?order=date_saved&searchQuery=&hash=…`
     * 其中 `hash` 从书单信息的 `link`（`/booklist/{id}/{hash}/{slug}.html`）提取，且必须携带。
     *
     * @param readlistId 书单 id
     * @param hash 书单 hash（来自 `readlist.hash` / `extractBooklistHash(readlist.link)`）
     * @param page 页码（从 1 开始）
     * @param order 排序，默认 `date_saved`
     * @param searchQuery 书单内搜索关键词，空串表示不过滤
     * @return 书籍页（每本按 `BookInfo` 解码，含分页信息）
     */
    public static func books(client: ZlibClient, readlistId: Int64, hash!: String,
        page!: Int64 = 1, order!: String = "date_saved",
        searchQuery!: String = ""): BooklistBooksPage {
        if (hash.trimAscii().isEmpty()) {
            throw ZlibError.apiFailure("/booklist/${readlistId}/get-books/${page}",
                "获取书单书籍必须提供书单 hash")
        }
        let query = ArrayList<(String, String)>()
        query.add(("order", order))
        query.add(("searchQuery", searchQuery))
        query.add(("hash", hash))
        let path = withQuery("/booklist/${readlistId}/get-books/${page}", query.toArray())
        let form = ArrayList<(String, String)>()
        form.add(("page", "${page}"))
        form.add(("order", order))
        form.add(("searchQuery", searchQuery))
        form.add(("hash", hash))
        let root = client.postPapiFormJson(path, form.toArray())
        BooklistBooksPage.fromRoot(root)
    }
}
