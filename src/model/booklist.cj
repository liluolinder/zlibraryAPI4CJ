package zlibraryAPI4CJ.model

import std.collection.*
import std.convert.*
import stdx.encoding.json.*
import zlibraryAPI4CJ.core.*

/**
 * 从书单页相对/绝对地址提取书单 hash。
 * 支持 `/booklist/{id}/{hash}/{slug}.html` 以及带域名的完整地址、查询参数。
 */
public func extractBooklistHash(link: String): String {
    if (link.isEmpty()) {
        return ""
    }
    let withoutQuery = link.split("?")[0].split("#")[0]
    let parts = withoutQuery.split("/")
    let clean = ArrayList<String>()
    for (part in parts) {
        if (part != "") {
            clean.add(part)
        }
    }
    var result = ""
    for (i in 0..clean.size) {
        if (i + 2 < clean.size && clean[i] == "booklist") {
            result = clean[i + 2]
            break
        }
    }
    return result
}

/**
 * 把 papi 返回的紧凑数字文本转成整数。
 *
 * 实测书单列表的 `quantity` / `views` / `comments` 是数字字符串或
 * 带 K/M/B 后缀的缩写（如 "53"、"157K"、"1K"、"1.2K"）；
 * 无法识别时返回 0。
 */
func parseCompactCount(raw: String): Int64 {
    var text = raw.trimAscii()
    if (text.isEmpty()) {
        return 0
    }
    while (text.endsWith("+")) {
        text = text[0..(text.size - 1)].trimAscii()
    }
    text = text.replace(",", "").trimAscii()
    if (text.isEmpty()) {
        return 0
    }
    let upper = text.toAsciiUpper()
    var multiplier: Int64 = 1
    if (upper.endsWith("K")) {
        multiplier = 1000
        text = text[0..(text.size - 1)].trimAscii()
    } else if (upper.endsWith("M")) {
        multiplier = 1000000
        text = text[0..(text.size - 1)].trimAscii()
    } else if (upper.endsWith("B")) {
        multiplier = 1000000000
        text = text[0..(text.size - 1)].trimAscii()
    }
    if (text.isEmpty()) {
        return 0
    }
    try {
        return Int64.parse(text) * multiplier
    } catch (_: Exception) {
        ()
    }
    try {
        return Int64(Float64.parse(text) * Float64(multiplier))
    } catch (_: Exception) {
        return 0
    }
}

/**
 * 书单列表里用于预览的一本书。
 *
 * 新版 papi 的 `readlists[*].books` 给的是 id/title/author/coverUrl/link，
 * 其中 `coverUrl` 是绝对地址。
 */
public class ReadlistPreviewBook <: ToString {
    public var id: Int64 = 0
    public var title: String = ""
    public var author: String = ""
    public var coverUrl: String = ""
    public var link: String = ""

    public static func fromJsonObject(obj: JsonObject): ReadlistPreviewBook {
        let book = ReadlistPreviewBook()
        book.id = readInt(obj, "id")
        book.title = readString(obj, "title")
        book.author = readString(obj, "author")
        book.coverUrl = readString(obj, "coverUrl")
        book.link = readString(obj, "link")
        book
    }

    public func toString(): String {
        "ReadlistPreviewBook(${id}, ${title})"
    }
}

/**
 * 一份书单。
 *
 * 端点为网站前端的内部接口：
 * `GET /papi/booklist/get-page/{page}?order=…&searchQuery=…&color=…&access=…`
 * 新版响应（2026-12-18 实测）把作者与预览书直接内嵌在每项里。
 */
public class Readlist <: ToString {
    /** 书单 id。 */
    public var id: Int64 = 0
    /** 创建者用户 id。 */
    public var userId: Int64 = 0
    public var title: String = ""
    public var description: String = ""
    /** 作者昵称。 */
    public var author: String = ""
    /** 作者主页相对地址。 */
    public var authorProfile: String = ""
    /** 作者头像地址（可能为空）。 */
    public var authorAvatar: String = ""
    /** 是否公开。 */
    public var publicReadlist: Bool = true
    /** 是否是编辑精选。 */
    public var editorsChoice: Bool = false
    /** 浏览数（由 `views` 紧凑文本解析）。 */
    public var viewsCount: Int64 = 0
    /** 书籍总数（由 `quantity` 紧凑文本解析）。 */
    public var booksCount: Int64 = 0
    /** 评论数（由 `comments` 紧凑文本解析）。 */
    public var commentsCount: Int64 = 0
    /** 书单配色编号（网站前端用）。 */
    public var color: Int64 = 0
    /** 书单页相对地址（接口字段为 `href`）。 */
    public var link: String = ""
    /** 从 link 中提取的书单 hash，获取书单书籍时必须携带。 */
    public var hash: String = ""
    /**
     * 本份书单内嵌的预览书（书单 id → 预览列表）。
     *
     * 与 `BooklistPage.previews` 内容一致：Readlist 自带一份，页面级 Map 继续保留。
     */
    public var previews: HashMap<String, ArrayList<ReadlistPreviewBook>> =
        HashMap<String, ArrayList<ReadlistPreviewBook>>()

    public static func fromJsonObject(obj: JsonObject): Readlist {
        let readlist = Readlist()
        readlist.id = readInt(obj, "id")
        readlist.userId = readInt(obj, "userId")
        readlist.title = readString(obj, "title")
        readlist.description = readString(obj, "description")
        readlist.author = readString(obj, "author")
        readlist.authorProfile = readString(obj, "authorProfile")
        readlist.authorAvatar = readString(obj, "authorAvatar")
        readlist.publicReadlist = readBoolOr(obj, "public", true)
        readlist.editorsChoice = readBoolOr(obj, "editorsChoice", false)
        readlist.viewsCount = parseCompactCount(readString(obj, "views"))
        readlist.booksCount = parseCompactCount(readString(obj, "quantity"))
        readlist.commentsCount = parseCompactCount(readString(obj, "comments"))
        readlist.color = readInt(obj, "color")
        readlist.link = readString(obj, "href")
        readlist.hash = extractBooklistHash(readlist.link)
        let embedded = decodeEach(arrayFieldOf(obj, "books"),
            {bookObj => ReadlistPreviewBook.fromJsonObject(bookObj)})
        if (readlist.id > 0 && !embedded.isEmpty()) {
            readlist.previews["${readlist.id}"] = embedded
        }
        readlist
    }

    public func toString(): String {
        "Readlist(${id}, ${title}, ${booksCount} books)"
    }
}

/**
 * 书单列表页。
 *
 * 新版 `papi` 的列表响应：
 * - `readlists`：本页书单，每项内嵌作者与预览书 `books`；
 * - `nextPage`：下一页页码（0 表示没有更多）。
 * `previews` 由内嵌的 `readlists[*].books` 按书单 id 建索引。
 */
public class BooklistPage <: ToString {
    public var readlists: ArrayList<Readlist> = ArrayList<Readlist>()
    public var previews: HashMap<String, ArrayList<ReadlistPreviewBook>> =
        HashMap<String, ArrayList<ReadlistPreviewBook>>()
    /** 下一页页码；0 表示没有更多。 */
    public var nextPage: Int64 = 0

    /** 某份书单的预览书籍（没有时为 None）。 */
    public func previewOf(readlistId: Int64): ?ArrayList<ReadlistPreviewBook> {
        previews.get("${readlistId}")
    }

    public static func fromRoot(root: JsonObject): BooklistPage {
        let page = BooklistPage()
        let rawReadlists = arrayFieldOf(root, "readlists")
        page.readlists = decodeEach(rawReadlists,
            {obj => Readlist.fromJsonObject(obj)})
        page.nextPage = readIntOr(root, "nextPage", 0)
        // 两边都保留：Readlist 自带内嵌预览，同时汇总到页面级 previews 供原有 API 使用。
        for (readlist in page.readlists) {
            for ((key, books) in readlist.previews) {
                page.previews[key] = books
            }
        }
        page
    }

    public func toString(): String {
        "BooklistPage(${readlists.size}/${nextPage})"
    }
}

/**
 * 书单里的书籍页。
 *
 * 端点为 `POST /papi/booklist/{id}/get-books/{page}?order=...&searchQuery=...&hash=...`；每本书包在
 * `{"book": {...}}` 里，与 eapi 的 `BookInfo` 字段一致。
 * `pagination` 字段与 eapi 分页同名同义。
 */
public class BooklistBooksPage <: ToString {
    public var books: ArrayList<BookInfo> = ArrayList<BookInfo>()
    public var limit: Int64 = 20
    public var current: Int64 = 1
    public var totalItems: Int64 = 0
    public var totalPages: Int64 = 0
    /** 是否有上一页。 */
    public var before: Bool = false
    /** 是否有下一页。 */
    public var next: Bool = false

    /** 本页条数。 */
    public func size(): Int64 {
        Int64(books.size)
    }

    public static func fromRoot(root: JsonObject): BooklistBooksPage {
        let page = BooklistBooksPage()
        for (item in arrayFieldOf(root, "books")) {
            match (item.kind()) {
                case JsObject =>
                    match (objectFieldOf(item.asObject(), "book")) {
                        case Some(bookObject) =>
                            page.books.add(BookInfo.fromJsonObject(bookObject))
                        case None => ()
                    }
                case _ => ()
            }
        }
        match (objectFieldOf(root, "pagination")) {
            case Some(pagination) =>
                page.limit = readIntOr(pagination, "limit", 20)
                page.current = readIntOr(pagination, "current", 1)
                page.totalItems = readIntOr(pagination, "total_items", 0)
                page.totalPages = readIntOr(pagination, "total_pages", 0)
                page.before = readBoolOr(pagination, "before", false)
                page.next = readBoolOr(pagination, "next", false)
            case None => ()
        }
        page
    }

    public func toString(): String {
        "BooklistBooksPage(${current}/${totalPages}, ${books.size} books)"
    }
}
