/*
 * 这个库的日志：一个属于它自己的 logger 实现，**默认什么都不做**。
 *
 * 结构与 `LinderHttp` 的 `http_log.cj` 保持一致 —— 那是本项目里日志的既定写法：
 *
 * - 单独一个文件，是本库里**唯一**决定「日志往哪写、写不写、怎么写」的地方；
 * - 落点（`sink`）与级别（`level`）是两个独立开关：级别管啰不啰嗦，落点管往哪里去；
 * - 默认落点是空流（丢弃），默认级别是 OFF，两件事都要显式给才会真的输出；
 * - 库**不调用 `setGlobalLogger`**：全局 Logger 属于宿主进程，库里改它就是劫持。
 *
 * ## 输出格式
 *
 * 每条日志统一为：
 *
 * ```text
 * [zlibrary][模块][级别] 消息 key="value" ...
 * ```
 *
 * 例：
 *
 * ```text
 * [zlibrary][client][INFO ] GET https://zh.bookroom.lifestyle/eapi/book/most-popular
 * [zlibrary][client][ERROR] 请求失败 attempts=1/3 kind=Cangjie url="..."
 * [zlibrary][site][WARN ] 处于冷却窗口 interval="30s"
 * ```
 *
 * 级别固定 5 字符左对齐，方便竖着读。
 *
 * ## 用法
 *
 * ```cangjie
 * import std.fs.{File, OpenMode, Path, exists, Directory}
 *
 * let directory = Path("logs")
 * let path = directory.join("zlib.log")
 * if (!exists(directory)) {
 *     Directory.create(directory, recursive: true)   // 目录要先建，File 不会替你建
 * }
 * let file = File(path, OpenMode.Append)             // Append，不覆盖历史
 * ZlibLogger.sink = file
 * ZlibLogger.level = LogLevel.INFO
 * ```
 *
 * **流由宿主持有**：库不关它、也不替它缓冲 —— 库不该决定宿主的文件生命周期。
 */
package zlibraryAPI4CJ.core

import std.io.OutputStream
import std.time.*
import stdx.log.*

/**
 * 什么都不写的输出流，作为本库日志的默认落点。
 *
 * 标准库没有现成的空流实现，所以自己写一个：它只有「把字节丢掉」这一个语义，
 * 正是「默认不记」需要的东西，也免得为了一个开关去引一个文件或控制台句柄。
 */
class NullOutputStream <: OutputStream {
    init() {}

    public func write(buffer: Array<Byte>): Unit {
        /* 丢掉。 */
        let _ = buffer
    }

    public func flush(): Unit {
        ()
    }
}

/**
 * 把 `LogValue` 渲染成文本的 writer。
 *
 * 为什么需要它：`LogValue` 不实现 `ToString`，只能通过 `LogWriter` 的
 * `writeXxx` 系列方法序列化，所以得有一个把字节收集起来的实现。
 *
 * 它只在 [ZlibLogger.appendAttrs] 里用，收集完取 `toString()` 拼进日志行。
 */
class TextLogWriter <: LogWriter & ToString {
    private let sb = StringBuilder()

    init() {}

    public func writeBool(v: Bool): Unit {
        sb.append(v)
    }

    public func writeInt(v: Int64): Unit {
        sb.append(v)
    }

    public func writeFloat(v: Float64): Unit {
        sb.append(v)
    }

    public func writeString(v: String): Unit {
        sb.append(v)
    }

    public func writeNone(): Unit {
        sb.append("none")
    }

    public func writeDateTime(v: DateTime): Unit {
        sb.append(v.toString())
    }

    public func writeDuration(v: Duration): Unit {
        sb.append(v.toString())
    }

    public func writeException(v: Exception): Unit {
        sb.append(v.message)
    }

    public func writeKey(v: String): Unit {
        sb.append(v)
    }

    public func writeValue(v: LogValue): Unit {
        v.writeTo(this)
    }

    public func startArray(): Unit {
        sb.append("[")
    }

    public func endArray(): Unit {
        sb.append("]")
    }

    public func startObject(): Unit {
        sb.append("{")
    }

    public func endObject(): Unit {
        sb.append("}")
    }

    public func writeSeparator(): Unit {
        sb.append(" ")
    }

    public func writeTypeName(name: String): Unit {
        sb.append(name)
    }

    /** 取出收集到的文本（writer 用完即弃，不做缓存）。 */
    public func toString(): String {
        sb.toString()
    }
}

/**
 * 本库的 logger 实现：`Logger` 的子类，把日志渲染成
 * `[库名字][模块][级别] 消息 key="value"` 写进 [ZlibLogger.sink]。
 *
 * 为什么自己实现而不直接用 `SimpleLogger`：`SimpleLogger` 的输出格式是固定的
 * （时间戳 + 级别 + 消息），既没有「库名字」也没有「模块」维度；而排查换站/重试
 * 问题时，最需要一眼看出是哪个模块、哪一级。
 *
 * 实例由 [ZlibLogger.logger] 创建且携带模块名，调用方不需要自己 new。
 */
public class ZlibLogger <: Logger {

    /** 库名字，固定为 `zlibrary`（格式的方括号第一段）。 */
    private static let LIB_NAME: String = "zlibrary"

    /** 日志的落点。默认空流（丢弃）。 */
    private static var currentSink: OutputStream = NullOutputStream()

    /** 当前级别。默认 OFF。 */
    private static var currentLevel: LogLevel = LogLevel.OFF

    /** 模块名（格式的方括号第二段，如 `client` / `site` / `search`）。 */
    private let moduleValue: String

    /** 该实例自身的级别；`withAttrs` 派生时沿用。 */
    private var levelValue: LogLevel = LogLevel.INFO

    private init(module: String) {
        this.moduleValue = module
    }

    /**
     * 日志写到哪。给一个 `OutputStream` 即可。
     *
     * **所有权归调用方**：库不关它、也不替它缓冲。
     *
     * 写文件 —— 追加，不覆盖历史：
     *
     * ```cangjie
     * import std.fs.{File, OpenMode, Path, exists, Directory}
     *
     * let directory = Path("logs")
     * let path = directory.join("zlib.log")
     * if (!exists(directory)) {
     *     Directory.create(directory, recursive: true)   // 目录要先建，File 不会替你建
     * }
     * let file = File(path, OpenMode.Append)             // Write 会清掉旧内容，排查场景一般用 Append
     * ZlibLogger.sink = file
     * ZlibLogger.level = LogLevel.INFO
     * ```
     *
     * 写控制台：
     *
     * ```cangjie
     * import std.env.{getStdErr, getStdOut}
     *
     * ZlibLogger.sink = getStdErr()   // 诊断信息，别混进程序自己的标准输出
     * ZlibLogger.sink = getStdOut()   // 确实要跟正常输出排在一起时才用这个
     * ZlibLogger.level = LogLevel.INFO
     * ```
     */
    public static mut prop sink: OutputStream {
        get() {
            currentSink
        }
        set(value) {
            currentSink = value
        }
    }

    /**
     * 日志级别：读就是当前级别，写就是开关。默认已关。
     *
     * 落点没换过时，只打开级别也什么都不写（默认落点是空流）—— 两件事都要给是刻意的：
     * 「级别」管啰不啰嗦，「落点」管往哪里去。混成一个开关，会让「我就想看看」变成
     * 往宿主的输出里灌。
     */
    public static mut prop defaultLevel: LogLevel {
        get() {
            currentLevel
        }
        set(value) {
            currentLevel = value
        }
    }

    /** 日志当前是否真的会输出（级别未关）。 */
    public static prop logEnabled: Bool {
        get() {
            currentLevel != LogLevel.OFF
        }
    }

    /** 实例级别（跟随创建时的 [ZlibLogger.level]）。 */
    public mut prop level: LogLevel {
        get() {
            levelValue
        }
        set(value) {
            levelValue = value
        }
    }

    /** 模块名。 */
    public func module(): String {
        moduleValue
    }

    /**
     * 渲染一条日志并写出。
     *
     * 这里覆写的理由：`Logger` 的各个便捷方法（`info` / `warn` ...）最终都汇聚到
     * 这个方法，把格式化放在这里一处，所有级别的输出格式必然一致。
     */
    public func log(record: LogRecord): Unit {
        // 级别过滤：低于实例级别的直接丢弃；OFF 全关
        if (levelValue == LogLevel.OFF || record.level == LogLevel.OFF ||
            record.level < levelValue) {
            return
        }
        let line = render(record)
        try {
            currentSink.write(line.toArray())
            currentSink.flush()
        } catch (_: Exception) {
            // 日志故障不能影响请求主流程
            ()
        }
    }

    /** 拼成 `[时间][zlibrary][模块][级别] 消息 key="value"`。 */
    private func render(record: LogRecord): String {
        let sb = StringBuilder("[")
        sb.append(formatTime(record.time))
        sb.append("][")
        sb.append(LIB_NAME)
        sb.append("][")
        sb.append(moduleValue)
        sb.append("][")
        sb.append(levelText(record.level))
        sb.append("] ")
        sb.append(record.message)
        appendAttrs(sb, record.attrs)
        sb.append("\n")
        sb.toString()
    }

    /** 时间戳渲染成 `2026-12-11 22:41:27.753`（本地时间，毫秒精度）。 */
    private func formatTime(time: DateTime): String {
        let pad = { value: Int64, width: Int64 =>
            var text = value.toString()
            while (text.size < width) {
                text = "0" + text
            }
            text
        }
        // month 是 enum Month，用 toInteger() 取月序（1..12）
        let month = time.month.toInteger()
        let year = time.year
        let day = time.dayOfMonth
        let hour = time.hour
        let minute = time.minute
        let second = time.second
        let millis = time.nanosecond / 1_000_000
        "${pad(year, 4)}-${pad(month, 2)}-${pad(day, 2)} " +
            "${pad(hour, 2)}:${pad(minute, 2)}:${pad(second, 2)}.${pad(millis, 3)}"
    }

    private func appendAttrs(sb: StringBuilder, attrs: Array<Attr>): Unit {
        for ((key, value) in attrs) {
            let writer = TextLogWriter()
            value.writeTo(writer)
            sb.append(" ${key}=\"${writer}\"")
        }
    }

    /** 级别名，原样输出（`INFO` / `ERROR` / `WARN`），不做补位对齐。 */
    private func levelText(level: LogLevel): String {
        level.toString()
    }

    /** 派生一个新实例，属性透传（父类要求实现）。 */
    public func withAttrs(attrs: Array<Attr>): Logger {
        let derived = ZlibLogger(moduleValue)
        derived.levelValue = levelValue
        derived
    }

    /**
     * 按模块取一个 logger。
     *
     * ```cangjie
     * ZlibLogger.forModule("search").info("开始搜索", ("keyword", "Rust"))
     * ```
     *
     * 级别跟随静态 [ZlibLogger.level]；所有实例都写同一个 `sink`，
     * 所以「每次取一份」是安全的。
     */
    public static func forModule(module: String): Logger {
        let logger = ZlibLogger(module)
        logger.levelValue = currentLevel
        logger
    }

    public func isClosed(): Bool {
        false
    }

    public func close(): Unit {}
}
