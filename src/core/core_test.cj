package zlibraryAPI4CJ.core

import std.collection.*
import std.fs.*
import stdx.encoding.json.*
import linderHttp.*

/**
 * core 层单元测试。
 *
 * 全部离线：只测纯函数与解析逻辑（站点规范化、凭证 Cookie、查询串编码、
 * 信封/错误映射、客户端生命周期），不发起任何真实网络请求。
 * 需要联网才能验证的东西（接口是否还能用）不在单元测试范围内。
 */
@Test
class ZlibHostTest {
    @TestCase
    func testNormalize(): Unit {
        @Expect(ZlibHost.of("https://example.com/").url, "https://example.com")
        @Expect(ZlibHost.of("https://example.com/eapi").url, "https://example.com")
        @Expect(ZlibHost.of("https://example.com/eapi/").url, "https://example.com")
        @Expect(ZlibHost.of("  https://example.com/  ").url, "https://example.com")
        @Expect(ZlibHost.of("https://a.com/x").eapi, "https://a.com/x/eapi")
    }

    @TestCase
    func testOrigin(): Unit {
        @Expect(ZlibHost.of("https://a.com").origin, "https://a.com/")
        @Expect(ZlibHost.of("https://a.com").isValid, true)
        // 官方域名列表不在本库定义（由前端维护）：这里只验证地址规范化不再依赖任何内置候选。
        @Expect(ZlibHost.of("zh.z-library.sk").url, "zh.z-library.sk")
    }

    @TestCase
    func testEmptyThrows(): Unit {
        var caught = false
        try {
            ZlibHost.of("   ")
        } catch (err: ZlibError) {
            caught = err.kind == ZlibErrorKind.BadResponse
        }
        @Expect(caught, true)
    }

    @TestCase
    func testLocationResolve(): Unit {
        @Expect(resolveLocation("https://a.com", "/x"), "https://a.com/x")
        @Expect(resolveLocation("https://a.com/p", "https://b.com/y"), "https://b.com/y")
        @Expect(resolveLocation("https://a.com/p", "next"), "https://a.com/next")
        @Expect(originOf("https://a.com:8443/p/q"), "https://a.com:8443")
        @Expect(originOf("https://a.com"), "https://a.com")
    }
}

@Test
class NavigationHeadersTest {
    @TestCase
    func testApplyNavigationHeaders(): Unit {
        let headers = Headers()
        applyNavigationHeaders(headers)
        @Expect(headers.firstOr("sec-fetch-dest", ""), "document")
        @Expect(headers.firstOr("sec-fetch-mode", ""), "navigate")
        @Expect(headers.firstOr("sec-fetch-site", ""), "none")
        @Expect(headers.firstOr("upgrade-insecure-requests", ""), "1")
        @Expect(headers.firstOr("source", ""), "android")
    }
}

@Test
class ZlibCredentialTest {
    @TestCase
    func testAnonymous(): Unit {
        let credential = ZlibCredential.anonymous()
        @Expect(credential.isLoggedIn, false)
        @Expect(credential.siteLanguage, ZLIB_DEFAULT_SITE_LANGUAGE)
        // 游客也要带语言 Cookie，否则站点会按 IP 猜语言
        @Expect(credential.toCookieHeader().contains("siteLanguageV2="), true)
        @Expect(credential.toRequestHeaders().size, 0)
    }

    @TestCase
    func testLoggedIn(): Unit {
        let credential = ZlibCredential.of(42, "secret")
        @Expect(credential.isLoggedIn, true)
        @Expect(credential.userId, "42")
        @Expect(credential.toCookieHeader().contains("remix_userid=42"), true)
        @Expect(credential.toCookieHeader().contains("remix_userkey=secret"), true)
        @Expect(credential.toRequestHeaders().size, 2)
        // 不打印密钥
        @Expect(credential.toString().contains("secret"), false)
    }

    @TestCase
    func testFromCookieString(): Unit {
        let credential = ZlibCredential.fromCookieString(
            "remix_userid=123; remix_userkey=abc; siteLanguageV2=en")
        @Expect(credential.userId, "123")
        @Expect(credential.userKey, "abc")
        @Expect(credential.siteLanguage, "en")
        @Expect(credential.isLoggedIn, true)
    }

    @TestCase
    func testWithMethodsAreImmutable(): Unit {
        let base = ZlibCredential.of(1, "k")
        let updated = base.withSiteLanguage("de")
        @Expect(base.siteLanguage, ZLIB_DEFAULT_SITE_LANGUAGE)
        @Expect(updated.siteLanguage, "de")
        @Expect(updated.userKey, "k")
    }
}

@Test
class QueryTest {
    @TestCase
    func testSetOverrides(): Unit {
        let query = Query().set("page", "1").set("page", "2")
        @Expect(query.size, 1)
        @Expect(query.toArray()[0][1], "2")
        @Expect(query.encode(), "page=2")
    }

    @TestCase
    func testAddKeepsDuplicates(): Unit {
        // 数组参数必须保留重复同名 key
        let query = Query().addAll("languages[]", ["german", "english"])
        @Expect(query.size, 2)
        @Expect(query.encode(), "languages%5b%5d=german&languages%5b%5d=english")
    }

    @TestCase
    func testOptionalAndInt(): Unit {
        let query = Query().setIfSome("order", None).setIfSome("order", Some("year")).setInt("page", 3)
        @Expect(query.encode(), "order=year&page=3")
    }

    @TestCase
    func testWithQuery(): Unit {
        @Expect(withQuery("https://a.com/x", Array<(String, String)>()), "https://a.com/x")
        @Expect(withQuery("https://a.com/x", [("p", "1")]), "https://a.com/x?p=1")
        @Expect(withQuery("https://a.com/x?q=0", [("p", "1")]), "https://a.com/x?q=0&p=1")
    }

    @TestCase
    func testPercentEncode(): Unit {
        @Expect(percentEncode("abc-._~"), "abc-._~")
        @Expect(percentEncode("中文"), "%e4%b8%ad%e6%96%87")
        @Expect(percentEncode("a b"), "a%20b")
        @Expect(percentEncode("a&b=c"), "a%26b%3dc")
    }

    @TestCase
    func testAppendPair(): Unit {
        let pairs = appendPair([("a", "1")], ("b", "2"))
        @Expect(pairs.size, 2)
        @Expect(pairs[1][0], "b")
    }
}

@Test
class ZlibEnvelopeTest {
    @TestCase
    func testSuccessForms(): Unit {
        @Expect(ZlibEnvelope.parse("{\"success\":1}").ok, true)
        @Expect(ZlibEnvelope.parse("{\"success\":true}").ok, true)
        @Expect(ZlibEnvelope.parse("{\"success\":\"1\"}").ok, true)
        @Expect(ZlibEnvelope.parse("{\"success\":0}").ok, false)
        @Expect(ZlibEnvelope.parse("{}").ok, false)
    }

    @TestCase
    func testFields(): Unit {
        let envelope = ZlibEnvelope.parse(
            "{\"success\":1,\"books\":[{\"id\":1},{\"id\":2}],\"pagination\":{\"total_pages\":3}}")
        @Expect(envelope.unwrap(path: "/x").get("books").isSome(), true)
        @Expect(envelope.arrayField("books").size, 2)
        @Expect(envelope.arrayField("missing").size, 0)
        @Expect(envelope.objectField("pagination").isSome(), true)
        @Expect(envelope.objectField("missing").isNone(), true)
        @Expect(envelope.errorText, "")
    }

    @TestCase
    func testErrorNotFound(): Unit {
        let envelope = ZlibEnvelope.parse("{\"success\":0,\"error\":\"Nothing has been found\"}")
        @Expect(envelope.ok, false)
        @Expect(envelope.errorText, "Nothing has been found")
        var caught = false
        try {
            envelope.unwrap(path: "/book/1/x")
        } catch (err: ZlibError) {
            caught = err.kind == ZlibErrorKind.NotFound
        }
        @Expect(caught, true)
    }

    @TestCase
    func testErrorLogin(): Unit {
        let envelope = ZlibEnvelope.parse("{\"success\":0,\"error\":\"Please login\"}")
        var caught = false
        try {
            envelope.unwrap(path: "/user/book/saved")
        } catch (err: ZlibError) {
            caught = err.kind == ZlibErrorKind.NotLoggedIn
        }
        @Expect(caught, true)
    }

    @TestCase
    func testErrorLoginChinese(): Unit {
        // 2026-11-10 实测（zh.eva101.ru）：未登录接口返回
        // HTTP 400 + {"success":0,"error":"登录到您的账户"}
        let envelope = ZlibEnvelope.parse("{\"success\":0,\"error\":\"登录到您的账户\"}")
        var caught = false
        try {
            envelope.unwrap(path: "/book/1/x/file")
        } catch (err: ZlibError) {
            caught = err.kind == ZlibErrorKind.NotLoggedIn
        }
        @Expect(caught, true)

        // 密码错误的文案不能被误判成“未登录”
        let wrong = ZlibEnvelope.parse("{\"success\":0,\"error\":\"电子邮件或密码错误\"}")
        var kind = ZlibErrorKind.ApiFailure
        try {
            wrong.unwrap(path: "/user/login")
        } catch (err: ZlibError) {
            kind = err.kind
        }
        @Expect(kind, ZlibErrorKind.ApiFailure)
    }

    @TestCase
    func testApiFailureMessage(): Unit {
        let envelope = ZlibEnvelope.parse("{\"success\":0,\"msg\":\"some failure\"}")
        var message = ""
        try {
            envelope.unwrap(path: "/x")
        } catch (err: ZlibError) {
            message = err.serverMessage
        }
        @Expect(message, "some failure")
    }

    @TestCase
    func testNonJsonThrows(): Unit {
        var caught = false
        try {
            ZlibEnvelope.parse("<html>blocked</html>", path: "/x")
        } catch (err: ZlibError) {
            caught = err.kind == ZlibErrorKind.BadResponse
        }
        @Expect(caught, true)
        var empty = false
        try {
            ZlibEnvelope.parse("")
        } catch (_: ZlibError) {
            empty = true
        }
        @Expect(empty, true)
    }

    @TestCase
    func testLenientReaders(): Unit {
        let obj = parseJsonObject(
            "{\"i\":\"12\",\"f\":\"1.5\",\"b\":1,\"s\":123,\"n\":null,\"o\":{\"x\":1},\"a\":[1,2]}")
        @Expect(readInt(obj, "i"), 12)
        @Expect(readInt(obj, "missing"), 0)
        @Expect(readIntOr(obj, "missing", 7), 7)
        @Expect(readFloat(obj, "f"), 1.5)
        @Expect(readBool(obj, "b"), true)
        @Expect(readString(obj, "s"), "123")
        @Expect(readOptionalString(obj, "n").isNone(), true)
        @Expect(readOptionalString(obj, "missing").isNone(), true)
        @Expect(objectFieldOf(obj, "o").isSome(), true)
        @Expect(arrayFieldOf(obj, "a").size, 2)
        @Expect(arrayFieldOf(obj, "o").size, 0)
    }

    @TestCase
    func testDecodeEachSkipsBadItems(): Unit {
        let items = arrayFieldOf(
            parseJsonObject("{\"books\":[{\"id\":1},\"oops\",{\"id\":2}]}"), "books")
        let numbers = decodeEach<Int64>(items) { item =>
            let id = readInt(item, "id")
            if (id == 0) {
                throw ZlibError.apiFailure("/test", "bad item")
            }
            id
        }
        @Expect(numbers.size, 2)
        @Expect(numbers[0], 1)
        @Expect(numbers[1], 2)
    }
}

@Test
class ZlibErrorTest {
    @TestCase
    func testKinds(): Unit {
        @Expect(ZlibErrorKind.ApiFailure == ZlibErrorKind.ApiFailure, true)
        @Expect(ZlibErrorKind.NotFound == ZlibErrorKind.ApiFailure, false)
        @Expect(ZlibErrorKind.NotFound.isRetryable, false)
        @Expect(ZlibErrorKind.Closed.toString(), "Closed")
        @Expect(ZlibErrorKind.Closed.code, 6)
    }

    @TestCase
    func testHttpStatusMapping(): Unit {
        @Expect(ZlibError.httpStatus("u", 403, "x").kind, ZlibErrorKind.Forbidden)
        @Expect(ZlibError.httpStatus("u", 404, "x").kind, ZlibErrorKind.NotFound)
        @Expect(ZlibError.httpStatus("u", 500, "x").kind, ZlibErrorKind.BadResponse)
        // 长 HTML 预览会被截断，避免异常消息过长
        var longText = ""
        var index = 0
        while (index < 1000) {
            longText += "x"
            index++
        }
        let error = ZlibError.badResponse("/x", longText)
        @Expect(error.detail.size < 400, true)
    }

    @TestCase
    func testUnauthorized(): Unit {
        @Expect(ZlibError.notLoggedIn("/x").isUnauthorized, true)
        @Expect(ZlibError.closed().isRetryable, false)
    }
}

@Test
class TextTest {
    @TestCase
    func testTruncateRunes(): Unit {
        @Expect(truncateRunes("中文abc", 2), "中文...")
        @Expect(truncateRunes("中文", 5), "中文")
        @Expect(truncateRunes("中文", 0), "")
        @Expect(truncateRunes("abcdef", 3, suffix: ""), "abc")
    }

    @TestCase
    func testTruncateBytesSafe(): Unit {
        @Expect(truncateBytesSafe("中文", 4, suffix: ""), "中")
        @Expect(truncateBytesSafe("abc", 2, suffix: ""), "ab")
        @Expect(truncateBytesSafe("abc", 10), "abc")
        @Expect(truncateBytesSafe("abc", 0, suffix: ""), "")
    }

    @TestCase
    func testPlainTextStripsTags(): Unit {
        @Expect(plainText("<p>Hello <b>world</b></p>"), "Hello world")
        @Expect(plainText("普通中文"), "普通中文")
        @Expect(plainText(""), "")
        // 自闭合与带属性的标签
        @Expect(plainText("<a href=\"x\">link</a>"), "link")
        @Expect(plainText("a<br/>b"), "a\nb")
    }

    @TestCase
    func testPlainTextDecodesEntities(): Unit {
        @Expect(plainText("A &amp; B"), "A & B")
        @Expect(plainText("&lt;tag&gt;"), "<tag>")
        @Expect(plainText("&quot;q&quot;"), "\"q\"")
        @Expect(plainText("it&#39;s"), "it's")
        @Expect(plainText("a&nbsp;b"), "a b")
        // 未知实体与未闭合实体原样保留，不能吞内容
        @Expect(plainText("x &weird; y"), "x &weird; y")
        @Expect(plainText("x &amp"), "x &amp")
    }

    @TestCase
    func testPlainTextKeepsParagraphs(): Unit {
        // 服务端简介实测是 <p> 分段，必须保留换行，否则整段挤成一坨
        @Expect(plainText("<p>a</p><p>b</p>"), "a\nb")
        @Expect(plainText("<div>x</div><br/>y"), "x\ny")
        // 连续空段合并，不产生大段空行
        @Expect(plainText("<p></p><p>only</p>"), "only")
        @Expect(plainText("<p>a</p><p></p><p>b</p>"), "a\nb")
        // 首尾由标签产生的空白要去掉
        @Expect(plainText("<p> a </p>"), "a")
    }
}

@Test
class ZlibClientTest {
    @TestCase
    func testUrls(): Unit {
        let client = ZlibClient.create(baseUrl: "https://example.com/eapi")
        @Expect(client.baseUrl, "https://example.com")
        @Expect(client.eapiUrl, "https://example.com/eapi")
        @Expect(client.apiUrl("/book/1/x"), "https://example.com/eapi/book/1/x")
        @Expect(client.apiUrl("book/1/x"), "https://example.com/eapi/book/1/x")
        client.close()
    }

    @TestCase
    func testCredentialDerivationIsImmutable(): Unit {
        let client = ZlibClient.create(baseUrl: "https://example.com")
        let authed = client.withCredential(ZlibCredential.of(1, "k"))
        @Expect(client.credential.isLoggedIn, false)
        @Expect(authed.credential.isLoggedIn, true)
        @Expect(authed.baseUrl, client.baseUrl)
        client.close()
    }

    @TestCase
    func testBaseUrlDerivation(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com")
        let moved = client.withBaseUrl("https://b.com/eapi")
        @Expect(moved.baseUrl, "https://b.com")
        @Expect(client.baseUrl, "https://a.com")
        client.close()
    }

    @TestCase
    func testClosedClientThrows(): Unit {
        let client = ZlibClient.create(baseUrl: "https://example.com")
        @Expect(client.isClosed(), false)
        client.close()
        @Expect(client.isClosed(), true)
        var caught = false
        try {
            client.getRaw("/x")
        } catch (err: ZlibError) {
            caught = err.kind == ZlibErrorKind.Closed
        }
        @Expect(caught, true)
    }

    @TestCase
    func testCredentialFromCookiesFallback(): Unit {
        let client = ZlibClient.create(baseUrl: "https://example.com",
            credential: ZlibCredential.of(9, "kk"))
        // 没有网络请求，Cookie 存储为空 → 回退到当前凭证
        @Expect(client.credentialFromCookies().userId, "9")
        client.close()
    }

    @TestCase
    func testConfigCopy(): Unit {
        let config = ZlibClientConfig()
        config.maxConnectionsPerHost = 3
        let cloned = config.copy()
        cloned.maxConnectionsPerHost = 5
        @Expect(config.maxConnectionsPerHost, 3)
        @Expect(cloned.maxConnectionsPerHost, 5)
        @Expect(config.autoRetry, true)
        @Expect(config.maxAttempts, 3)
    }
}

// ---------------------------------------------------------------------------
// 站点管理：自定义站（优先）+ 种子站（换站）+ 自动重试决策
// ---------------------------------------------------------------------------

@Test
class ZlibSitesTest {
    @TestCase
    func testDefaults(): Unit {
        let sites = ZlibSites(customUrl: "https://a.com/eapi/")
        @Expect(sites.customUrl(), "https://a.com")
        @Expect(sites.current().url, "https://a.com")
        @Expect(sites.hasSeed(), false)
        @Expect(sites.seedUrl(), "")
        @Expect(sites.fallbackToSeed(), true)
    }

    @TestCase
    func testSeedNormalized(): Unit {
        let sites = ZlibSites(customUrl: "https://a.com", seed: "https://seed.com/eapi/")
        @Expect(sites.seedUrl(), "https://seed.com")
        @Expect(sites.hasSeed(), true)
        // 空种子站 = 关闭自动换站
        let empty = ZlibSites(customUrl: "https://a.com", seed: "   ")
        @Expect(empty.hasSeed(), false)
        @Expect(empty.seedUrl(), "")
    }

    @TestCase
    func testAdoptOverwritesCustomSite(): Unit {
        let sites = ZlibSites(customUrl: "https://old.com")
        @Expect(sites.current().url, "https://old.com")
        sites.adopt(ZlibHost.of("https://new.com"))
        // 换站后「原本的自定义站」被覆盖
        @Expect(sites.current().url, "https://new.com")
        @Expect(sites.customUrl(), "https://new.com")
        sites.setCustomUrl("https://manual.com/eapi")
        @Expect(sites.current().url, "https://manual.com")
    }

    @TestCase
    func testRefreshCooldown(): Unit {
        let sites = ZlibSites(customUrl: "https://a.com", seed: "https://seed.com")
        @Expect(sites.beginRefresh(), true) // 首次允许
        @Expect(sites.beginRefresh(), false) // 冷却窗口内拒绝，避免打爆种子站
        @Expect(sites.beginRefresh(force: true), true) // 手动强制
        @Expect(sites.refreshCount(), 2)
        @Expect(sites.lastRefreshAtMillis() > 0, true)
    }

    @TestCase
    func testDerivationIsIndependent(): Unit {
        let sites = ZlibSites(customUrl: "https://a.com", seed: "https://seed.com")
        let derived = sites.withCustomUrl("https://b.com")
        @Expect(sites.customUrl(), "https://a.com")
        @Expect(derived.customUrl(), "https://b.com")
        @Expect(derived.seedUrl(), "https://seed.com")
        let seeded = sites.withSeed("https://s2.com")
        @Expect(seeded.seedUrl(), "https://s2.com")
        @Expect(sites.seedUrl(), "https://seed.com")
    }

    @TestCase
    func testSnapshot(): Unit {
        let sites = ZlibSites(customUrl: "https://a.com", seed: "https://seed.com",
            refreshInterval: Duration.second * 5, fallbackToSeed: false)
        @Expect(sites.snapshot().currentUrl, "https://a.com")
        @Expect(sites.snapshot().seedUrl, "https://seed.com")
        @Expect(sites.snapshot().refreshIntervalSeconds, 5)
        @Expect(sites.snapshot().fallbackToSeed, false)
        @Expect(sites.toString().contains("a.com"), true)
    }

    @TestCase
    func testSiteChangeListener(): Unit {
        let sites = ZlibSites(customUrl: "https://a.com")
        let events = ArrayList<String>()
        let id = sites.addSiteChangeListener({ old: String, new: String =>
            events.add("${old}->${new}")
        })
        @Expect(id > 0, true)
        sites.adopt(ZlibHost.of("https://b.com"))
        @Expect(events.size, 1)
        @Expect(events[0], "https://a.com->https://b.com")
        // 同址不触发
        sites.adopt(ZlibHost.of("https://b.com"))
        @Expect(events.size, 1)
        // 手动注销后不再触发
        @Expect(sites.removeSiteChangeListener(id), true)
        @Expect(sites.removeSiteChangeListener(id), false)
        sites.adopt(ZlibHost.of("https://c.com"))
        @Expect(events.size, 1)
        sites.clearSiteChangeListeners()
    }

    @TestCase
    func testSiteChangeListenerExceptionIsIsolated(): Unit {
        let sites = ZlibSites(customUrl: "https://a.com")
        let _ = sites.addSiteChangeListener({ _old: String, _new: String =>
            throw Exception("listener boom")
        })
        // 监听器抛异常不能阻止换站
        sites.adopt(ZlibHost.of("https://b.com"))
        @Expect(sites.current().url, "https://b.com")
        sites.clearSiteChangeListeners()
    }
}

@Test
class PlanSiteRefreshTest {
    @TestCase
    func testCurrentSiteRedirectWins(): Unit {
        // 当前站失败但是跳转入口 → 直接用它的 Location
        let probe: (String) -> ZlibProbe = { url =>
            if (url == "https://old.com") {
                ZlibProbe(url, UInt16(302), "https://new.com")
            } else {
                ZlibProbe(url, UInt16(0), "")
            }
        }
        let result = planSiteRefresh("https://old.com", "https://seed.com", probe, true)
        @Expect(result.getOrThrow().url, "https://new.com")
    }

    @TestCase
    func testFallsBackToSeedRedirect(): Unit {
        // 当前站不是跳转（真失败）→ 退回种子站拿 Location
        let probe: (String) -> ZlibProbe = { url =>
            if (url == "https://seed.com") {
                ZlibProbe(url, UInt16(301), "https://moved.example")
            } else {
                ZlibProbe(url, UInt16(0), "")
            }
        }
        let result = planSiteRefresh("https://dead.com", "https://seed.com", probe, true)
        @Expect(result.getOrThrow().url, "https://moved.example")
    }

    @TestCase
    func testUsesSeedWhenReachableWithoutRedirect(): Unit {
        // 种子站可达但没有跳转：允许兜底就直接用它，否则失败
        let probe: (String) -> ZlibProbe = { url =>
            if (url == "https://seed.com") {
                ZlibProbe(url, UInt16(200), "")
            } else {
                ZlibProbe(url, UInt16(0), "")
            }
        }
        @Expect(planSiteRefresh("https://dead.com", "https://seed.com", probe, true).isSome(), true)
        @Expect(planSiteRefresh("https://dead.com", "https://seed.com", probe, false).isNone(), true)
    }

    @TestCase
    func testBothFail(): Unit {
        // 当前站和种子站都失败 → None（调用方抛错）
        let probe: (String) -> ZlibProbe = { url => ZlibProbe(url, UInt16(0), "") }
        @Expect(planSiteRefresh("https://dead.com", "https://seed.com", probe, true).isNone(), true)
    }

    @TestCase
    func testNoSeedConfigured(): Unit {
        let probe: (String) -> ZlibProbe = { url => ZlibProbe(url, UInt16(0), "") }
        @Expect(planSiteRefresh("https://dead.com", "", probe, true).isNone(), true)
    }
}
@Test
class ExtractDomainListTest {
    @TestCase
    func testArrayOfStrings(): Unit {
        let root = parseJsonObject("{\"success\":1,\"domains\":[\"a.com\",\"b.com\"]}")
        let list = extractDomainList(root)
        @Expect(list.size, 2)
        @Expect(list[0], "a.com")
    }

    @TestCase
    func testArrayOfObjects(): Unit {
        let root = parseJsonObject(
            "{\"domains\":[{\"domain\":\"a.com\"},{\"url\":\"https://b.com/abc\"}]}")
        let list = extractDomainList(root)
        @Expect(list.size, 2)
        @Expect(list[0], "a.com")
        @Expect(list[1], "https://b.com/abc")
    }

    @TestCase
    func testMapForm(): Unit {
        let root = parseJsonObject("{\"domains\":{\"a.com\":{\"status\":1},\"b.com\":{}}}")
        let list = extractDomainList(root)
        @Expect(list.size, 2)
    }

    @TestCase
    func testCommaString(): Unit {
        let root = parseJsonObject("{\"domains\":\"a.com, b.com\"}")
        @Expect(extractDomainList(root).size, 2)
    }

    @TestCase
    func testDedupe(): Unit {
        let root = parseJsonObject("{\"domains\":[\"a.com\",\"a.com\",\"a.com\"]}")
        @Expect(extractDomainList(root).size, 1)
    }

    @TestCase
    func testNoiseIgnored(): Unit {
        // 未知形状的字符串字段（语言名）不能被当成域名
        let root = parseJsonObject("{\"success\":1,\"data\":{\"names\":[\"English\",\"German\"]}}")
        @Expect(extractDomainList(root).size, 0)
    }
}

@Test
class NormalizeDomainTest {
    @TestCase
    func testBareDomain(): Unit {
        @Expect(normalizeDomain("z-library.sk").getOrThrow().url, "https://z-library.sk")
        @Expect(normalizeDomain("https://z-library.sk/book/1").getOrThrow().url,
            "https://z-library.sk")
        @Expect(normalizeDomain("//c.com").getOrThrow().url, "https://c.com")
    }

    @TestCase
    func testRootRelativeUsesSeed(): Unit {
        @Expect(normalizeDomain("/login", seed: "https://seed.com/eapi").getOrThrow().url,
            "https://seed.com")
    }

    @TestCase
    func testInvalid(): Unit {
        @Expect(normalizeDomain("   ").isNone(), true)
        @Expect(normalizeDomain("/x").isNone(), true)
    }
}

@Test
class SwitchSiteDecisionTest {
    @TestCase
    func testDecision(): Unit {
        // 域名层面可能有问题 → 换站重试
        @Expect(shouldSwitchSite(ZlibErrorKind.BadResponse), true)
        @Expect(shouldSwitchSite(ZlibErrorKind.Forbidden), true)
        // 业务/凭证/资源问题 → 换站无用，直接抛
        @Expect(shouldSwitchSite(ZlibErrorKind.ApiFailure), false)
        @Expect(shouldSwitchSite(ZlibErrorKind.NotLoggedIn), false)
        @Expect(shouldSwitchSite(ZlibErrorKind.NotFound), false)
        @Expect(shouldSwitchSite(ZlibErrorKind.Closed), false)
        @Expect(shouldSwitchSite(ZlibErrorKind.Cangjie), false)
    }
}

@Test
class ClientSitesTest {
    @TestCase
    func testCreateWithSeed(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com", seed: "https://seed.com")
        @Expect(client.baseUrl, "https://a.com")
        @Expect(client.eapiUrl, "https://a.com/eapi")
        @Expect(client.sites.seedUrl(), "https://seed.com")
        @Expect(client.sites.snapshot().currentUrl, "https://a.com")
        client.close()
    }

    @TestCase
    func testSetCustomSiteChangesRequestTarget(): Unit {
        let client = ZlibClient.create(baseUrl: "https://old.com")
        @Expect(client.apiUrl("/x"), "https://old.com/eapi/x")
        // 自动换站走的就是这个方法；这里验证「覆盖后立即生效」
        client.setCustomSite("https://new.com/eapi")
        @Expect(client.baseUrl, "https://new.com")
        @Expect(client.apiUrl("/x"), "https://new.com/eapi/x")
        client.close()
    }

    @TestCase
    func testRefreshSiteWithoutSeeds(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com")
        @Expect(client.refreshSite(), false)
        @Expect(client.refreshSite(force: true), false)
        client.close()
    }

    @TestCase
    func testWithBaseUrlDoesNotMutateOriginal(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com", seed: "https://seed.com")
        let moved = client.withBaseUrl("https://b.com")
        @Expect(client.baseUrl, "https://a.com")
        @Expect(moved.baseUrl, "https://b.com")
        @Expect(moved.sites.seedUrl(), "https://seed.com")
        client.close()
    }
}

@Test
class RetryExecutionTest {
    @TestCase
    func testSwitchableFailureRetriesUpToMaxAttempts(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com")
        let counter = TestCounters()
        var caught = false
        try {
            client.execute<Int64>({ host =>
                counter.inc()
                throw ZlibError.badResponse("/x", "<html>blocked</html>")
            }, refreshOnFailure: true)
        } catch (err: ZlibError) {
            caught = err.kind == ZlibErrorKind.BadResponse
        }
        @Expect(counter.value, 3) // 默认 maxAttempts = 3
        @Expect(caught, true)
        client.close()
    }

    @TestCase
    func testBusinessFailureIsNotRetried(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com")
        let counter = TestCounters()
        try {
            client.execute<Int64>({ host =>
                counter.inc()
                throw ZlibError.apiFailure("/x", "nope")
            }, refreshOnFailure: true)
        } catch (_: ZlibError) {
            ()
        }
        @Expect(counter.value, 1) // 业务失败换站无用，只尝试一次
        client.close()
    }

    @TestCase
    func testRetryUsesNewlyAdoptedSite(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com")
        let seen = ArrayList<String>()
        var result: Int64 = 0
        try {
            result = client.execute<Int64>({ host =>
                seen.add(host.url)
                if (host.url == "https://a.com") {
                    // 模拟一次换站（真实流程由 refreshSite 调 sites.adopt）
                    client.setCustomSite("https://b.com")
                    throw ZlibError.badResponse("/x", "<html>blocked</html>")
                }
                42
            }, refreshOnFailure: true)
        } catch (_: ZlibError) {
            result = -1
        }
        @Expect(result, 42)
        @Expect(seen.size, 2)
        @Expect(seen[0], "https://a.com")
        @Expect(seen[1], "https://b.com") // 重试确实用了换站后的地址
        client.close()
    }

    @TestCase
    func testUnwrappedTransportExceptionIsRetried(): Unit {
        // 实测 LinderHttp 偶发把底层 stdx 异常直接漏到外层（不是 HttpError）：
        // 这类本质仍是传输失败，应当重试，而不是一次抖动就失败。
        let client = ZlibClient.create(baseUrl: "https://a.com")
        let counter = TestCounters()
        var result: Int64 = 0
        try {
            result = client.execute<Int64>({ host =>
                counter.inc()
                if (counter.value == 1) {
                    throw Exception("read response timeout and the connection is closed")
                }
                7
            }, refreshOnFailure: true)
        } catch (_: Exception) {
            result = -1
        }
        @Expect(counter.value, 2)
        @Expect(result, 7)
        client.close()
    }

    @TestCase
    func testAutoRetryCanBeDisabled(): Unit {
        let config = ZlibClientConfig()
        config.autoRetry = false
        let client = ZlibClient.create(baseUrl: "https://a.com", config: config)
        let counter = TestCounters()
        try {
            client.execute<Int64>({ host =>
                counter.inc()
                throw ZlibError.badResponse("/x", "<html>blocked</html>")
            }, refreshOnFailure: true)
        } catch (_: ZlibError) {
            ()
        }
        @Expect(counter.value, 1)
        client.close()
    }

    @TestCase
    func testMaxAttemptsCanBeConfigured(): Unit {
        let config = ZlibClientConfig()
        config.maxAttempts = 2
        let client = ZlibClient.create(baseUrl: "https://a.com", config: config)
        let counter = TestCounters()
        try {
            client.execute<Int64>({ host =>
                counter.inc()
                throw ZlibError.badResponse("/x", "<html>blocked</html>")
            }, refreshOnFailure: true)
        } catch (_: ZlibError) {
            ()
        }
        @Expect(counter.value, 2)
        client.close()
    }
}

/**
 * 统一异常类型：调用方只需要 `catch (err: ZlibError)`。
 *
 * 网络层（HttpError / stdx 异常）与文件系统异常都必须在客户端边界被包装成
 * `ZlibError`，原始异常保留在 `cause`。
 */
@Test
class UnifiedErrorTest {
    @TestCase
    func testUnhandledExceptionBecomesZlibError(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com")
        var kind: ?ZlibErrorKind = None
        var hasCause = false
        try {
            client.execute<Int64>({ host => throw Exception("tls boom") },
                refreshOnFailure: true)
        } catch (err: ZlibError) {
            kind = Some(err.kind)
            hasCause = err.cause.isSome()
        }
        @Expect(kind.isSome(), true)
        // Cangjie 运行时/标准库的底层异常（非 HttpError、非 FS）归 Cangjie
        @Expect(kind.getOrThrow() == ZlibErrorKind.Cangjie, true)
        @Expect(hasCause, true)
        client.close()
    }

    @TestCase
    func testHttpErrorIsWrappedIntoSingleType(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com")
        var wrapped = false
        try {
            client.execute<Int64>({ host =>
                throw HttpError(ErrorKind.Transport, "tls boom")
            }, refreshOnFailure: true)
        } catch (err: ZlibError) {
            wrapped = err.kind == ZlibErrorKind.Cangjie && err.cause.isSome()
        }
        @Expect(wrapped, true)
        client.close()
    }

    @TestCase
    func testWrappedHttpErrorDetailUsesDescribe(): Unit {
        // HttpError.describe() 比 message 信息量大：类别 + URL + 重试次数
        let httpError = HttpError(ErrorKind.Connect, "Failed to resolve address x",
            url: "https://x.example/eapi/book/1", attempts: 2)
        let wrapped = ZlibError.wrapUnhandled("/book/1", httpError)
        @Expect(wrapped.kind == ZlibErrorKind.Cangjie, true)
        @Expect(wrapped.detail.contains("Connect"), true)
        @Expect(wrapped.detail.contains("https://x.example/eapi/book/1"), true)
        @Expect(wrapped.detail.contains("attempts=2"), true)
        @Expect(wrapped.cause.isSome(), true)
    }

    @TestCase
    func testWrappedStatusErrorDetailHasStatusAndBody(): Unit {
        // StatusError.describe() 还带状态码与响应体开头
        let statusError = StatusError(403, "Forbidden", url: "https://x.example/eapi/book/1",
            attempts: 1, bodyPreview: "<html>blocked</html>")
        let wrapped = ZlibError.wrapUnhandled("/book/1", statusError)
        @Expect(wrapped.detail.contains("HTTP 403"), true)
        @Expect(wrapped.detail.contains("blocked"), true)
    }

    @TestCase
    func testCangjieRetryableFromCause(): Unit {
        // Cangjie 类别本身不表态，由 cause 决定：可重试的 HttpError → true
        let retryable = ZlibError.wrapUnhandled("/x",
            HttpError(ErrorKind.Timeout, "read timeout"))
        @Expect(retryable.kind == ZlibErrorKind.Cangjie, true)
        @Expect(retryable.isRetryable, true)
        let fatal = ZlibError.wrapUnhandled("/x", Exception("boom"))
        @Expect(fatal.kind == ZlibErrorKind.Cangjie, true)
        @Expect(fatal.isRetryable, false)
    }

    @TestCase
    func testMessageIsPlainAndDetailHasKindPrefix(): Unit {
        // 约定：message 纯文案；detail = "[kind] message"
        let error = ZlibError.apiFailure("/x", "boom")
        @Expect(error.message, "boom")
        @Expect(error.detail, "[ApiFailure] boom")
        // toString 里的 message 字段同样是纯文案
        @Expect(error.toString(),
            "ZlibError(kind=ApiFailure, path=/x, status=0, message=boom)")
    }

    @TestCase
    func testCangjieKind(): Unit {
        let error = ZlibError.cangjie("/user/profile", "stdx 底层异常")
        @Expect(error.kind == ZlibErrorKind.Cangjie, true)
        @Expect(error.kind.code, 7)
        @Expect(error.isRetryable, false)
        @Expect(error.kind.toString(), "Cangjie")
    }

    @TestCase
    func testWrapUnhandledKeepsPath(): Unit {
        let wrapped = ZlibError.wrapUnhandled("/book/1/x", Exception("boom"))
        @Expect(wrapped.path, "/book/1/x")
        @Expect(wrapped.kind == ZlibErrorKind.Cangjie, true)
        @Expect(wrapped.cause.isSome(), true)
    }
}

/**
 * 启动时直接带凭证：凭证必须真正生效，而不只是存了个字段。
 *
 * 回归的是 bbapi 出现过的同类 bug：`create(credential:)` 看起来传了参数，
 * 但请求里没有凭证。根因是 LinderHttp 在 Cookie 存储非空时会用存储内容
 * 覆盖调用方手写的 `Cookie` 头；第一次请求后服务端下发 Set-Cookie，
 * 第二次请求凭证就丢了。本库在创建客户端时把凭证预置进 Cookie 存储。
 */
@Test
class StartupCredentialTest {
    @TestCase
    func testCreateStoresCredential(): Unit {
        let client = ZlibClient.create(baseUrl: "https://a.com",
            credential: ZlibCredential.of(42, "secret"))
        @Expect(client.credential.isLoggedIn, true)
        @Expect(client.credential.userId, "42")
        @Expect(client.credential.userKey, "secret")
        client.close()
    }

    @TestCase
    func testCredentialSeededIntoCookieStore(): Unit {
        let http = HttpClientBuilder().cookies(true).build()
        let client = ZlibClient.fromHttpClient(http, baseUrl: "https://a.com",
            credential: ZlibCredential.of(42, "secret"))
        var seeded = false
        match (http.cookies()) {
            case Some(store) =>
                var line = ""
                if (let Some(value) <- store.headerFor("https://a.com/eapi/")) {
                    line = value
                }
                seeded = line.contains("remix_userid=42") &&
                    line.contains("remix_userkey=secret")
            case None => ()
        }
        @Expect(seeded, true)
        client.close()
    }

    @TestCase
    func testCookieRoundTripKeepsCredential(): Unit {
        let original = ZlibCredential.of(42, "secret", siteLanguage: "en")
        let restored = ZlibCredential.fromCookieString(original.toCookieHeader())
        @Expect(restored.userId, "42")
        @Expect(restored.userKey, "secret")
        @Expect(restored.siteLanguage, "en")
        @Expect(restored.isLoggedIn, true)
    }

    @TestCase
    func testWithCredentialDerivesLoggedInClient(): Unit {
        let anon = ZlibClient.create(baseUrl: "https://a.com")
        let logged = anon.withCredential(ZlibCredential.of(1, "k"))
        @Expect(logged.credential.isLoggedIn, true)
        @Expect(logged.credential.userId, "1")
        logged.close()
    }
}

/**
 * 测试用可变计数器。
 *
 * 仓颉不允许逃逸闭包捕获**可变局部变量**（CJ030），所以计数放在堆对象里：
 * 闭包捕获的是不可变的 `let` 绑定，修改的是对象字段，合法。
 */
class TestCounters {
    public var value: Int64 = 0

    public func inc(): Unit {
        value++
    }
}
