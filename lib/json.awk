# json.awk - 将 JSON 展平成 Bash 可读取的 JSON Pointer 记录。
#
# 用法: LC_ALL=C awk -f lib/json.awk file.json
# 输出: <pointer>\t<type>\t<value>
#   type: o=object, a=array, s=string, n=number, b=boolean, z=null
#   a 的 value 是数组长度；o 的 value 为空。
#
# 只输出标量和容器节点，不保留对象的键顺序（容器节点在子节点之后输出）。
# 字符串中的换行/制表符会被替换为空格，便于逐行读取。

BEGIN {
    ORS = "\n"
}

{
    buf = buf $0 "\n"
}

END {
    # 去掉 UTF-8 BOM
    if (substr(buf, 1, 3) == "\357\273\277") {
        buf = substr(buf, 4)
    }
    S = buf
    N = length(S)
    P = 1

    skip_ws()
    if (P > N) {
        fail("输入为空")
    }
    parse_value("")
    skip_ws()
    if (P <= N) {
        fail("JSON 末尾存在多余内容，字节位置 " P)
    }
}

function fail(msg) {
    printf "json.awk: %s\n", msg > "/dev/stderr"
    exit 1
}

function emit(path, type, value) {
    # Bash 关联数组不能使用空字符串作为下标，因此根节点的元数据用 "#" 表示。
    # 根节点的子节点仍然是 "/key" 或 "/0"。
    if (path == "") {
        path = "#"
    }
    printf "%s\t%s\t%s\n", path, type, value
}

function skip_ws(   c) {
    while (P <= N) {
        c = substr(S, P, 1)
        if (c == " " || c == "\t" || c == "\n" || c == "\r") {
            P++
        } else {
            break
        }
    }
}

function parse_value(path,   c, rest, tok) {
    skip_ws()
    if (P > N) {
        fail("意外的输入结束")
    }
    c = substr(S, P, 1)

    if (c == "{") {
        parse_object(path)
    } else if (c == "[") {
        parse_array(path)
    } else if (c == "\"") {
        emit(path, "s", parse_string())
    } else if (c == "t" && substr(S, P, 4) == "true") {
        P += 4
        emit(path, "b", "1")
    } else if (c == "f" && substr(S, P, 5) == "false") {
        P += 5
        emit(path, "b", "0")
    } else if (c == "n" && substr(S, P, 4) == "null") {
        P += 4
        emit(path, "z", "")
    } else if (c == "-" || (c >= "0" && c <= "9")) {
        rest = substr(S, P)
        if (match(rest, /^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/)) {
            tok = substr(rest, 1, RLENGTH)
            P += RLENGTH
            emit(path, "n", tok)
        } else {
            fail("无效的数字，字节位置 " P)
        }
    } else {
        fail("意外字符 '" c "'，字节位置 " P)
    }
}

function parse_object(path,   c, key, child) {
    P++                    # {
    skip_ws()
    if (substr(S, P, 1) == "}") {
        P++
        emit(path, "o", "")
        return
    }

    while (1) {
        skip_ws()
        if (substr(S, P, 1) != "\"") {
            fail("对象的键必须是字符串，字节位置 " P)
        }
        key = parse_string()
        skip_ws()
        if (substr(S, P, 1) != ":") {
            fail("缺少 ':'，字节位置 " P)
        }
        P++
        child = path "/" escape_pointer(key)
        parse_value(child)
        skip_ws()
        c = substr(S, P, 1)
        if (c == ",") {
            P++
            continue
        }
        if (c == "}") {
            P++
            break
        }
        fail("对象中缺少 ',' 或 '}'，字节位置 " P)
    }
    emit(path, "o", "")
}

function parse_array(path,   n, c) {
    P++                    # [
    skip_ws()
    if (substr(S, P, 1) == "]") {
        P++
        emit(path, "a", "0")
        return
    }

    n = 0
    while (1) {
        parse_value(path "/" n)
        n++
        skip_ws()
        c = substr(S, P, 1)
        if (c == ",") {
            P++
            continue
        }
        if (c == "]") {
            P++
            break
        }
        fail("数组中缺少 ',' 或 ']'，字节位置 " P)
    }
    emit(path, "a", n)
}

function parse_string(   out, c, e, cp, lo) {
    P++                    # 起始引号
    out = ""

    while (P <= N) {
        c = substr(S, P, 1)
        if (c == "\"") {
            P++
            # 控制字符会破坏逐行 TSV 格式；字符串值用于界面显示，替换为空格。
            gsub(/[\t\r\n]/, " ", out)
            return out
        }
        if (c == "\\") {
            P++
            if (P > N) {
                fail("字符串转义不完整")
            }
            e = substr(S, P, 1)
            if (e == "\"") {
                out = out "\""
            } else if (e == "\\") {
                out = out "\\"
            } else if (e == "/") {
                out = out "/"
            } else if (e == "b") {
                out = out " "
            } else if (e == "f") {
                out = out " "
            } else if (e == "n") {
                out = out " "
            } else if (e == "r") {
                out = out " "
            } else if (e == "t") {
                out = out " "
            } else if (e == "u") {
                cp = hex4(substr(S, P + 1, 4))
                P += 4
                # UTF-16 代理对
                if (cp >= 55296 && cp <= 56319 && substr(S, P + 1, 2) == "\\u") {
                    lo = hex4(substr(S, P + 3, 4))
                    if (lo >= 56320 && lo <= 57343) {
                        cp = 65536 + (cp - 55296) * 1024 + (lo - 56320)
                        P += 6
                    }
                }
                out = out utf8(cp)
            } else {
                fail("未知转义 \\" e)
            }
            P++
        } else {
            if (c == "\n") {
                fail("字符串内出现未转义的换行")
            }
            out = out c
            P++
        }
    }
    fail("字符串没有结束引号")
}

function hex4(s,   i, cp, d) {
    if (length(s) != 4) {
        fail("\\u 转义需要 4 位十六进制数")
    }
    cp = 0
    for (i = 1; i <= 4; i++) {
        d = index("0123456789abcdef", tolower(substr(s, i, 1)))
        if (d == 0) {
            fail("\\u 转义包含非十六进制字符")
        }
        cp = cp * 16 + (d - 1)
    }
    return cp + 0
}

# 以字节方式生成 UTF-8，保证在 mawk / gawk 下都得到相同的输出。
# 调用方需使用 LC_ALL=C。
function utf8(cp,   b1, b2, b3, b4) {
    if (cp < 0 || cp > 1114111) {
        cp = 65533
    }
    if (cp >= 55296 && cp <= 57343) {
        cp = 65533
    }
    if (cp == 0) {
        return ""
    }
    if (cp < 128) {
        return sprintf("%c", cp)
    }
    if (cp < 2048) {
        b1 = 192 + int(cp / 64)
        b2 = 128 + (cp % 64)
        return sprintf("%c%c", b1, b2)
    }
    if (cp < 65536) {
        b1 = 224 + int(cp / 4096)
        b2 = 128 + (int(cp / 64) % 64)
        b3 = 128 + (cp % 64)
        return sprintf("%c%c%c", b1, b2, b3)
    }
    b1 = 240 + int(cp / 262144)
    b2 = 128 + (int(cp / 4096) % 64)
    b3 = 128 + (int(cp / 64) % 64)
    b4 = 128 + (cp % 64)
    return sprintf("%c%c%c%c", b1, b2, b3, b4)
}

function escape_pointer(s) {
    gsub(/~/, "~0", s)
    gsub(/\//, "~1", s)
    return s
}
