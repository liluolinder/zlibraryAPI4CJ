package zlibraryAPI4CJ.core

/**
 * 按「字符（Rune）」安全截断字符串。
 *
 * 直接用 `text[0..n]` 是在**字节**上切：一个 3 字节的汉字被切掉一半
 * 就会产生非法 UTF-8 序列，后续输出/日志会抛 `Invalid utf8 byte sequence`。
 * 错误消息预览这类场景必须先按 Rune 边界切。
 *
 * @param text 原始字符串
 * @param maxRunes 最多保留的字符数
 * @param suffix 截断后追加的后缀（如 `...`）；传空串表示不加
 */
public func truncateRunes(text: String, maxRunes: Int64, suffix!: String = "..."): String {
    if (maxRunes <= 0) {
        return ""
    }
    let runes = text.toRuneArray()
    if (Int64(runes.size) <= maxRunes) {
        return text
    }
    var result = ""
    var count: Int64 = 0
    for (rune in runes) {
        if (count >= maxRunes) {
            break
        }
        result += String.fromUtf8(rune.toString().toArray())
        count++
    }
    result + suffix
}

/**
 * 按「字节」截断字符串，但保证不切碎 UTF-8 字符。
 *
 * 用于「最多 n 字节」的场景（例如把 HTML 预览塞进异常消息）：
 * 从上限位置往前回退，跳过 UTF-8 续字节（`0b10xxxxxx`）再切。
 */
public func truncateBytesSafe(text: String, maxBytes: Int64, suffix!: String = "..."): String {
    if (maxBytes <= 0) {
        return suffix
    }
    let bytes = text.toArray()
    if (Int64(bytes.size) <= maxBytes) {
        return text
    }
    var end = maxBytes
    while (end > 0 && (bytes[end] & 0xC0) == 0x80) {
        end--
    }
    String.fromUtf8(bytes[0..end]) + suffix
}

/** 解 HTML 常见命名实体。 */
private func decodeHtmlEntity(name: String): String {
    match (name) {
        case "amp" => "&"
        case "lt" => "<"
        case "gt" => ">"
        case "quot" => "\""
        case "apos" => "'"
        case "#39" => "'"
        case "nbsp" => " "
        case _ => "&" + name + ";"
    }
}

/** 块级标签：遇到时需要断段，否则整段简介会挤成一坨。 */
private func isBlockTag(name: String): Bool {
    match (name) {
        case "p" => true
        case "br" => true
        case "div" => true
        case "li" => true
        case "tr" => true
        case "h1" => true
        case "h2" => true
        case "h3" => true
        case "h4" => true
        case "h5" => true
        case "h6" => true
        case _ => false
    }
}

/** 是不是能出现在标签名里的字符（`<p>` / `<br/>` / `<h1`）。 */
private func isTagNameChar(ch: String): Bool {
    if (ch.isEmpty()) {
        return false
    }
    let r = ch.toRuneArray()[0]
    (r >= r'a' && r <= r'z') || (r >= r'A' && r <= r'Z') || (r >= r'0' && r <= r'9')
}

/**
 * 把 HTML 片段转成纯文本（去标签 + 解常见实体 + 保留分段）。
 *
 * 服务端多处字段是 HTML 片段，`BookInfo.description` 实测形如
 * `<p>第一段</p><p>第二段</p>`：直接丢进 `Text` / `Label` 会把标签原样显示出来。
 * 本函数不追求完整 HTML 解析（不处理 `<table>` 排版、脚本、注释），
 * 只做展示层需要的三件事：
 *
 * - 去掉所有标签，块级标签（`<p>` / `<br>` / `<div>` …）转成换行；
 * - 解 `&amp;` / `&lt;` / `&gt;` / `&quot;` / `&apos;` / `&#39;` / `&nbsp;`；
 *   不认识的实体原样保留，避免误吞内容；
 * - 合并连续块级分隔产生的空行，并去掉首尾空白。
 *
 * @param markup 原始 HTML 片段
 */
public func plainText(markup: String): String {
    let runes = markup.toRuneArray()
    var result = ""
    var inTag = false
    var inEntity = false
    var entity = ""
    var tagName = ""
    // 上一个写出的是否为换行，用来合并连续的块级分隔，避免出现大段空行
    var lastWasBreak = false
    for (rune in runes) {
        let ch = rune.toString()
        if (inTag) {
            // 标签内只收集名字部分，`</p>` 的 `/` 与属性前的空格都自然被忽略
            if (isTagNameChar(ch)) {
                tagName += ch
            } else if (ch == ">") {
                inTag = false
                if (isBlockTag(tagName.toAsciiLower()) && !result.isEmpty() && !lastWasBreak) {
                    result += "\n"
                    lastWasBreak = true
                }
                tagName = ""
            }
            continue
        }
        if (inEntity) {
            if (ch == ";") {
                let decoded = decodeHtmlEntity(entity)
                result += decoded
                if (decoded != " ") {
                    lastWasBreak = false
                }
                entity = ""
                inEntity = false
            } else if (ch == "<") {
                result += "&" + entity
                entity = ""
                inEntity = false
                inTag = true
                tagName = ""
            } else {
                entity += ch
            }
            continue
        }
        if (ch == "<") {
            inTag = true
            tagName = ""
            continue
        }
        if (ch == "&") {
            inEntity = true
            entity = ""
            continue
        }
        result += ch
        if (ch != " ") {
            lastWasBreak = false
        }
    }
    if (inEntity) {
        result += "&" + entity
    }
    result.trimAscii()
}
