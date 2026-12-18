package zlibraryAPI4CJ.booklist

import zlibraryAPI4CJ.core.*
import zlibraryAPI4CJ.model.*

/**
 * 书单模型单元测试。
 *
 * 样本取自 2026-12-18 真实 papi 响应（截断到两条），只验证新版内嵌结构的
 * 离线解码语义；网络请求由集成环境验证。
 */
@Test
class BooklistDecodeTest {
    private let PAGE_SAMPLE = """
{
  "success": 1,
  "nextPage": 2,
  "readlists": [
    {
      "id": 13273,
      "href": "/booklist/13273/d695c8/french-language-exercises.html",
      "title": "French language - Exercises",
      "author": "bingo",
      "authorProfile": "/profile/4228744/761818",
      "authorAvatar": "",
      "quantity": "53",
      "views": "17K",
      "comments": "1",
      "description": "Books of exercises",
      "color": 0,
      "userId": 4228744,
      "public": true,
      "editorsChoice": true,
      "books": [
        {"id": 675970, "title": "Practice Makes Perfect: Complete French Grammar",
         "author": "Annie Heminway",
         "coverUrl": "https://example.org/covers/french.jpg",
         "link": "/book/jyk9BEJd3M/practice-makes-perfect-complete-french-grammar.html"},
        {"id": 675971, "title": "Second preview", "author": "Another",
         "coverUrl": "https://example.org/covers/second.jpg",
         "link": "/book/second.html"}
      ]
    },
    {
      "id": 164993,
      "href": "/booklist/164993/530b43/arts-crafts-making-things-1.html",
      "title": "Arts * Crafts",
      "author": "irishd1988",
      "authorProfile": "/profile/2032/bd44a1",
      "authorAvatar": "https://example.org/avatar.jpg",
      "quantity": "1K",
      "views": "1.2K",
      "comments": "999+",
      "description": "",
      "color": 2,
      "userId": 2032,
      "public": true,
      "editorsChoice": false,
      "books": []
    }
  ]
}
"""

    private let BOOKS_SAMPLE = """
{
  "success": 1,
  "books": [
    {"book": {
      "id": 1309401, "title": "The Noonday Demon", "author": "Andrew Solomon",
      "year": 2002, "language": "english", "extension": "epub",
      "filesize": 766976, "filesizeString": "749 KB",
      "hash": "f247aa", "href": "/book/Lb5DoboR9g/the-noonday-demon.html",
      "cover": "https://example.org/covers/demon.jpg", "description": "desc"
    }}
  ],
  "pagination": {"limit": 20, "current": 1, "before": false, "next": false,
                 "total_items": 7, "total_pages": 1}
}
"""

    @TestCase
    func testBooklistPageDecode(): Unit {
        let page = BooklistPage.fromRoot(parseJsonObject(PAGE_SAMPLE))
        @Expect(page.readlists.size, 2)
        @Expect(page.nextPage, 2)
        let first = page.readlists[0]
        @Expect(first.id, 13273)
        @Expect(first.userId, 4228744)
        @Expect(first.title, "French language - Exercises")
        @Expect(first.description, "Books of exercises")
        @Expect(first.author, "bingo")
        @Expect(first.authorProfile, "/profile/4228744/761818")
        @Expect(first.link, "/booklist/13273/d695c8/french-language-exercises.html")
        @Expect(first.hash, "d695c8")
        @Expect(first.booksCount, 53)
        @Expect(first.viewsCount, 17000)
        @Expect(first.commentsCount, 1)
        @Expect(first.editorsChoice, true)
        @Expect(first.publicReadlist, true)
        @Expect(first.previews.size, 1)
        @Expect(first.previews.get("13273").isSome(), true)
        @Expect(first.previews.get("13273").getOrThrow().size, 2)
        @Expect(first.previews.get("13273").getOrThrow()[0].title,
            "Practice Makes Perfect: Complete French Grammar")
        @Expect(page.previews.size, 1)
        let second = page.readlists[1]
        @Expect(second.author, "irishd1988")
        @Expect(second.authorAvatar, "https://example.org/avatar.jpg")
        @Expect(second.booksCount, 1000)
        @Expect(second.viewsCount, 1200)
        @Expect(second.commentsCount, 999)
        @Expect(second.color, 2)
        @Expect(second.editorsChoice, false)
        @Expect(second.previews.size, 0)
        @Expect(page.previewOf(164993).isNone(), true)
    }

    @TestCase
    func testBooklistPreviewDecode(): Unit {
        let page = BooklistPage.fromRoot(parseJsonObject(PAGE_SAMPLE))
        let previews = page.previewOf(13273)
        @Expect(previews.isSome(), true)
        let books = previews.getOrThrow()
        @Expect(books.size, 2)
        @Expect(books[0].id, 675970)
        @Expect(books[0].title, "Practice Makes Perfect: Complete French Grammar")
        @Expect(books[0].author, "Annie Heminway")
        @Expect(books[0].coverUrl, "https://example.org/covers/french.jpg")
        @Expect(books[0].link, "/book/jyk9BEJd3M/practice-makes-perfect-complete-french-grammar.html")
    }

    @TestCase
    func testExtractBooklistHash(): Unit {
        @Expect(extractBooklistHash(
            "/booklist/28054/6ab9c5/%E4%B8%AD%E4%BF%A1%E5%87%BA%E7%89%88.html"), "6ab9c5")
        @Expect(extractBooklistHash(
            "https://zh.merry101.ru/booklist/28054/6ab9c5/%E4%B8%AD%E4%BF%A1%E5%87%BA%E7%89%88.html?foo=bar"),
            "6ab9c5")
        @Expect(extractBooklistHash("/booklist/28054/"), "")
        @Expect(extractBooklistHash(""), "")
    }

    @TestCase
    func testBooklistBooksDecode(): Unit {
        let page = BooklistBooksPage.fromRoot(parseJsonObject(BOOKS_SAMPLE))
        @Expect(page.books.size, 1)
        @Expect(page.totalItems, 7)
        @Expect(page.totalPages, 1)
        @Expect(page.current, 1)
        @Expect(page.limit, 20)
        let book = page.books[0]
        @Expect(book.id, 1309401)
        @Expect(book.title, "The Noonday Demon")
        @Expect(book.extension, "epub")
        @Expect(book.filesizeString, "749 KB")
        @Expect(book.hash, "f247aa")
    }

    @TestCase
    func testEmptyBooklistPage(): Unit {
        let page = BooklistPage.fromRoot(parseJsonObject("{\"success\":1,\"readlists\":[]}"))
        @Expect(page.readlists.size, 0)
        @Expect(page.nextPage, 0)
        @Expect(page.previewOf(1).isNone(), true)
    }
}
