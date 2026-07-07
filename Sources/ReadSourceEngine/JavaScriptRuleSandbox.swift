import Foundation
import ReadCompatibility

#if canImport(CryptoKit)
import CryptoKit
#endif

#if canImport(JavaScriptCore)
@preconcurrency import JavaScriptCore
#endif

public typealias JavaScriptAjaxHandler = @Sendable (String) -> String

public struct JavaScriptRuleSandboxResult: Equatable, Sendable {
    public var value: JSONValue
    public var logs: [String]

    public init(value: JSONValue, logs: [String] = []) {
        self.value = value
        self.logs = logs
    }
}

public enum JavaScriptRuleError: Error, Equatable, LocalizedError, Sendable {
    case unavailable
    case scriptTooLarge(Int)
    case exception(String)
    case nonJSONResult(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            return "当前环境不支持执行书源 JavaScript 规则。"
        case .scriptTooLarge(let length):
            return "书源 JavaScript 规则过长（\(length) 字符），已超过兼容沙箱上限。"
        case .exception(let message):
            return "书源 JavaScript 规则执行失败：\(message)"
        case .nonJSONResult(let message):
            return "书源 JavaScript 规则返回值无法解析：\(message)"
        }
    }
}

public struct AndroidRuleShim: Codable, Equatable, Sendable {
    public var disabledAPIs: [String]

    public init(disabledAPIs: [String] = ["ajax", "webView", "file", "cookie"]) {
        self.disabledAPIs = disabledAPIs
    }

    public var bootstrapScript: String {
        #"""
        function __readVariable(key) {
          var normalizedKey = String(key);
          return vars[normalizedKey] == null ? "" : String(vars[normalizedKey]);
        }
        function __readChapterVariable(key) {
          var normalizedKey = String(key);
          var value = vars["chapterVariable." + normalizedKey];
          return value == null ? "" : String(value);
        }
        function __readNumberVariable(key, fallback) {
          var value = __readVariable(key);
          if (value === "") {
            return fallback;
          }
          var number = Number(value);
          return isNaN(number) ? fallback : number;
        }
        function __readBooleanVariable(key) {
          var value = __readVariable(key);
          if (value === "") {
            return false;
          }
          return !/^(?:false|no|not|0|0\.0|null)$/i.test(String(value).trim());
        }
        function __readMaybeJSON(value) {
          if (typeof value !== "string") {
            return value;
          }
          try {
            return JSON.parse(value);
          } catch (_) {
            return value;
          }
        }
        function __readJSONPathValue(root, rule) {
          var value = __readMaybeJSON(root);
          var path = String(rule == null ? "" : rule).trim();
          if (!path) {
            return value;
          }
          if (path.indexOf("@Json:") === 0 || path.indexOf("@json:") === 0) {
            path = path.slice(6);
          }
          if (path.charAt(0) === "$") {
            path = path.slice(1);
          }
          if (path.charAt(0) === ".") {
            path = path.slice(1);
          }
          if (!path) {
            return value;
          }
          var parts = path.replace(/\[(\d+)\]/g, ".$1").split(".");
          for (var i = 0; i < parts.length; i++) {
            var part = parts[i];
            if (!part) {
              continue;
            }
            if (part === "*") {
              if (Array.isArray(value)) {
                return value;
              }
              if (value && typeof value === "object") {
                return Object.keys(value).map(function(key) { return value[key]; });
              }
              return null;
            }
            if (value == null) {
              return null;
            }
            value = value[part];
          }
          return value;
        }
        function __readStringValue(value) {
          if (value == null) {
            return "";
          }
          return typeof value === "string" ? value : JSON.stringify(value);
        }
        var java = {
          get: function(key) {
            var chapterValue = __readChapterVariable(key);
            return chapterValue || __readVariable(key);
          },
          put: function(key, value) {
            var stringValue = value == null ? "" : String(value);
            vars[String(key)] = stringValue;
            return stringValue;
          },
          getString: function(rule) { return __readStringValue(__readJSONPathValue(result, rule)); },
          t2s: function(value) { return value == null ? "" : String(value); },
          toast: function() { return ""; },
          log: function(msg) { return typeof __readLog === "function" ? __readLog(msg) : msg; },
          md5Encode: function(value) {
            if (typeof __readMD5Encode === "function") {
              return __readMD5Encode(String(value == null ? "" : value));
            }
            throw new Error("java.md5Encode is unavailable in this runtime");
          },
          ajax: function(url) {
            var urlStr = Array.isArray(url) ? String(url[0] == null ? "" : url[0]) : String(url == null ? "" : url);
            if (typeof __readAjax === "function") {
              return String(__readAjax(urlStr) || "");
            }
            throw new Error("java.ajax is disabled in the compatibility sandbox");
          },
          webView: function() { throw new Error("java.webView is disabled in the compatibility sandbox"); },
          file: function() { throw new Error("java.file is disabled in the compatibility sandbox"); },
          cookie: function() { throw new Error("java.cookie is disabled in the compatibility sandbox"); }
        };
        function get(key) { return java.get(key); }
        function put(key, value) { return java.put(key, value); }
        function log(msg) { return java.log(msg); }
        var book = {
          getVariable: function(key) { return __readVariable(key); },
          putVariable: function(key, value) {
            var stringValue = value == null ? "" : String(value);
            vars[String(key)] = stringValue;
            return stringValue;
          }
        };
        var title = __readVariable("title") || __readVariable("chapterTitle");
        var chapterTitle = __readVariable("chapterTitle") || title;
        var nextChapterUrl = __readVariable("nextChapterUrl") || __readVariable("nextChapterURL");
        var chapter = {
          title: title,
          url: __readVariable("chapter.url") || __readVariable("chapterUrl") || __readVariable("chapterURL"),
          index: __readNumberVariable("chapter.index", 0),
          order: __readNumberVariable("chapter.order", __readNumberVariable("chapter.index", 0)),
          isVolume: __readBooleanVariable("chapter.isVolume"),
          isVip: __readBooleanVariable("chapter.isVip"),
          isVIP: __readBooleanVariable("chapter.isVIP") || __readBooleanVariable("chapter.isVip"),
          isPay: __readBooleanVariable("chapter.isPay"),
          tag: __readVariable("chapter.tag"),
          wordCount: __readVariable("chapter.wordCount"),
          baseUrl: __readVariable("chapter.baseUrl") || __readVariable("baseUrl"),
          baseURL: __readVariable("chapter.baseURL") || __readVariable("baseURL") || __readVariable("baseUrl"),
          imgUrl: __readVariable("chapter.imgUrl") || __readVariable("chapter.imageUrl") || __readVariable("chapter.imageURL"),
          imageUrl: __readVariable("chapter.imageUrl") || __readVariable("chapter.imgUrl") || __readVariable("chapter.imageURL"),
          imageURL: __readVariable("chapter.imageURL") || __readVariable("chapter.imageUrl") || __readVariable("chapter.imgUrl"),
          getVariable: function(key) { return __readChapterVariable(key); },
          putVariable: function(key, value) {
            var stringValue = value == null ? "" : String(value);
            vars["chapterVariable." + String(key)] = stringValue;
            return stringValue;
          }
        };
        var source = {
          key: vars.sourceKey || vars.sourceUrl || baseUrl,
          getKey: function() { return source.key || ""; },
          get: function(key) { return __readVariable("source." + String(key)) || __readVariable(key); },
          put: function(key, value) {
            var stringValue = value == null ? "" : String(value);
            vars["source." + String(key)] = stringValue;
            return stringValue;
          },
          getVariable: function() { return vars.sourceVariable || ""; },
          putVariable: function(value) {
            var stringValue = value == null ? "" : String(value);
            vars.sourceVariable = stringValue;
            return stringValue;
          }
        };
        function __readURLString(primary, fallbacks) {
          var value = primary == null ? "" : String(primary);
          var wrapped = new String(value);
          wrapped.match = function(pattern) {
            var candidates = [value].concat(fallbacks || []);
            for (var i = 0; i < candidates.length; i++) {
              var candidate = candidates[i] == null ? "" : String(candidates[i]);
              if (!candidate) {
                continue;
              }
              var matched = String.prototype.match.call(candidate, pattern);
              if (matched) {
                return matched;
              }
            }
            return null;
          };
          wrapped.toString = function() { return value; };
          wrapped.valueOf = function() { return value; };
          return wrapped;
        }

        var baseUrl = __readURLString(
          vars.baseUrl || vars.bookUrl || vars.bookURL || vars.url || vars.tocUrl || vars.tocURL || vars.chapterUrl || vars.chapterURL || "",
          [vars.bookUrl, vars.bookURL, vars.url, vars.tocUrl, vars.tocURL, vars.chapterUrl, vars.chapterURL]
        );
        function __readEscapeRegex(value) {
          return String(value).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        }

        function __readDecodeEntities(value) {
          return String(value)
            .replace(/&nbsp;/g, " ")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&quot;/g, "\"")
            .replace(/&#39;/g, "'")
            .replace(/&amp;/g, "&")
            .replace(/&#(\d+);/g, function(_, code) {
              return String.fromCharCode(parseInt(code, 10));
            });
        }

        function __readStripTags(value) {
          return __readDecodeEntities(String(value)
            .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, " ")
            .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, " ")
            .replace(/<[^>]+>/g, " "))
            .replace(/\s+/g, " ")
            .trim();
        }

        function __readUTF8Decode(bytes) {
          var output = "";
          var i = 0;
          while (i < bytes.length) {
            var first = bytes[i++] & 255;
            if (first < 128) {
              output += String.fromCharCode(first);
            } else if (first >= 192 && first < 224 && i < bytes.length) {
              var second = bytes[i++] & 63;
              output += String.fromCharCode(((first & 31) << 6) | second);
            } else if (first >= 224 && first < 240 && i + 1 < bytes.length) {
              var second3 = bytes[i++] & 63;
              var third3 = bytes[i++] & 63;
              output += String.fromCharCode(((first & 15) << 12) | (second3 << 6) | third3);
            } else if (first >= 240 && first < 248 && i + 2 < bytes.length) {
              var second4 = bytes[i++] & 63;
              var third4 = bytes[i++] & 63;
              var fourth4 = bytes[i++] & 63;
              var codePoint = ((first & 7) << 18) | (second4 << 12) | (third4 << 6) | fourth4;
              codePoint -= 65536;
              output += String.fromCharCode(55296 + (codePoint >> 10), 56320 + (codePoint & 1023));
            }
          }
          return output;
        }

        function __readUTF8Encode(value) {
          var string = String(value);
          var bytes = [];
          for (var i = 0; i < string.length; i++) {
            var codePoint = string.charCodeAt(i);
            if (codePoint >= 55296 && codePoint <= 56319 && i + 1 < string.length) {
              var next = string.charCodeAt(++i);
              codePoint = 65536 + ((codePoint - 55296) << 10) + (next - 56320);
            }
            if (codePoint < 128) {
              bytes.push(codePoint);
            } else if (codePoint < 2048) {
              bytes.push(192 | (codePoint >> 6), 128 | (codePoint & 63));
            } else if (codePoint < 65536) {
              bytes.push(224 | (codePoint >> 12), 128 | ((codePoint >> 6) & 63), 128 | (codePoint & 63));
            } else {
              bytes.push(240 | (codePoint >> 18), 128 | ((codePoint >> 12) & 63), 128 | ((codePoint >> 6) & 63), 128 | (codePoint & 63));
            }
          }
          return bytes;
        }

        function __readBase64DecodeBytes(value) {
          var alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
          var input = String(value || "").replace(/[\r\n\s]/g, "").replace(/-/g, "+").replace(/_/g, "/");
          var bytes = [];
          var buffer = 0;
          var bits = 0;
          for (var i = 0; i < input.length; i++) {
            var ch = input.charAt(i);
            if (ch === "=") {
              break;
            }
            var n = alphabet.indexOf(ch);
            if (n < 0) {
              continue;
            }
            buffer = (buffer << 6) | n;
            bits += 6;
            if (bits >= 8) {
              bits -= 8;
              bytes.push((buffer >> bits) & 255);
            }
          }
          return bytes;
        }

        function __readBase64EncodeBytes(bytes) {
          var alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
          var output = "";
          for (var i = 0; i < bytes.length; i += 3) {
            var b1 = bytes[i] & 255;
            var b2 = i + 1 < bytes.length ? bytes[i + 1] & 255 : 0;
            var b3 = i + 2 < bytes.length ? bytes[i + 2] & 255 : 0;
            var triple = (b1 << 16) | (b2 << 8) | b3;
            output += alphabet[(triple >> 18) & 63];
            output += alphabet[(triple >> 12) & 63];
            output += i + 1 < bytes.length ? alphabet[(triple >> 6) & 63] : "=";
            output += i + 2 < bytes.length ? alphabet[triple & 63] : "=";
          }
          return output;
        }

        function __readInnerHTML(outerHTML) {
          var match = String(outerHTML).match(/^<[\w:-]+(?:\s[^>]*)?>([\s\S]*)<\/[\w:-]+\s*>$/);
          return match ? match[1] : "";
        }

        function __readOpeningTag(outerHTML) {
          var match = String(outerHTML).match(/^<[\w:-]+(?:\s[^>]*)?>/);
          return match ? match[0] : "";
        }

        function __readAttr(openingTag, name) {
          var rawName = String(name || "");
          if (rawName.indexOf("abs:") === 0) {
            var relative = __readAttr(openingTag, rawName.slice(4));
            return __readResolveURL(relative);
          }
          name = rawName;
          var escapedName = __readEscapeRegex(name);
          var match = String(openingTag).match(new RegExp("\\s" + escapedName + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", "i"));
          if (!match) {
            return "";
          }
          return __readDecodeEntities(match[1] || match[2] || match[3] || "");
        }

        function __readResolveURL(value) {
          var url = String(value || "");
          if (!url) {
            return "";
          }
          if (/^[a-z][a-z0-9+.-]*:/i.test(url)) {
            return url;
          }
          var base = String(baseUrl || source.key || "");
          var originMatch = base.match(/^([a-z][a-z0-9+.-]*:\/\/[^\/?#]+)/i);
          if (url.indexOf("//") === 0) {
            var schemeMatch = base.match(/^([a-z][a-z0-9+.-]*:)/i);
            return (schemeMatch ? schemeMatch[1] : "https:") + url;
          }
          if (url.charAt(0) === "/") {
            return (originMatch ? originMatch[1] : "") + url;
          }
          var directory = base.replace(/[?#].*$/, "").replace(/\/[^\/]*$/, "/");
          return directory + url;
        }

        function __readSelector(selector) {
          var simple = String(selector || "").split(",")[0].trim().split(/\s+/).pop() || "";
          var parsed = { tag: "", id: "", className: "", attrName: "", attrOperator: "", attrValue: "", containsOwn: "" };
          var containsMatch = simple.match(/:containsOwn\((?:"([^"]*)"|'([^']*)'|([^)]+))\)/);
          if (containsMatch) {
            parsed.containsOwn = __readDecodeEntities(containsMatch[1] || containsMatch[2] || containsMatch[3] || "");
            simple = simple.replace(containsMatch[0], "");
          }
          var attrMatch = simple.match(/^(?:([A-Za-z][\w:-]*)?)?\[([\w:-]+)(?:([*^$|~]?=)(?:"([^"]*)"|'([^']*)'|([^\]]+)))?\]$/);
          if (attrMatch) {
            parsed.tag = attrMatch[1] || "";
            parsed.attrName = attrMatch[2] || "";
            parsed.attrOperator = attrMatch[3] || "";
            parsed.attrValue = attrMatch[4] || attrMatch[5] || attrMatch[6] || "";
            return parsed;
          }

          var tagMatch = simple.match(/^([A-Za-z][\w:-]*)/);
          if (tagMatch) {
            parsed.tag = tagMatch[1];
            simple = simple.slice(tagMatch[0].length);
          }
          var idMatch = simple.match(/#([\w:-]+)/);
          if (idMatch) {
            parsed.id = idMatch[1];
          }
          var classMatch = simple.match(/\.([\w:-]+)/);
          if (classMatch) {
            parsed.className = classMatch[1];
          }
          return parsed;
        }

        function __readAttrMatches(actual, operator, expected) {
          if (!operator) {
            return actual !== "";
          }
          if (operator === "=") {
            return actual === expected;
          }
          if (operator === "*=") {
            return actual.indexOf(expected) >= 0;
          }
          if (operator === "^=") {
            return actual.indexOf(expected) === 0;
          }
          if (operator === "$=") {
            return actual.slice(-expected.length) === expected;
          }
          if (operator === "~=") {
            return actual.split(/\s+/).indexOf(expected) >= 0;
          }
          if (operator === "|=") {
            return actual === expected || actual.indexOf(expected + "-") === 0;
          }
          return false;
        }

        function __readOuterHTMLAt(markup, start, openingTag, tagName) {
          if (/\/>$/.test(openingTag)) {
            return openingTag;
          }
          var tag = __readEscapeRegex(tagName);
          var tagRegex = new RegExp("<\\/?" + tag + "(?:\\s[^>]*)?>", "ig");
          tagRegex.lastIndex = start;
          var depth = 0;
          var match;
          while ((match = tagRegex.exec(markup)) !== null) {
            if (/^<\//.test(match[0])) {
              depth -= 1;
              if (depth === 0) {
                return markup.slice(start, match.index + match[0].length);
              }
            } else if (!/\/>$/.test(match[0])) {
              depth += 1;
            }
          }
          return openingTag;
        }

        function __readElement(owner, outerHTML) {
          return {
            text: function() { return __readStripTags(outerHTML); },
            html: function() { return __readInnerHTML(outerHTML); },
            outerHtml: function() { return outerHTML; },
            data: function() { return __readInnerHTML(outerHTML); },
            attr: function(name) { return __readAttr(__readOpeningTag(outerHTML), name); },
            select: function(selector) { return __readSelect({ _markup: outerHTML }, selector); },
            selectFirst: function(selector) {
              var selected = __readSelect({ _markup: outerHTML }, selector);
              return selected.length > 0 ? selected[0] : null;
            },
            remove: function() {
              owner._markup = owner._markup.split(outerHTML).join("");
              return this;
            },
            toString: function() { return outerHTML; },
            toJSON: function() { return outerHTML; }
          };
        }

        function __readSelect(owner, selector) {
          var parsed = __readSelector(selector);
          var tagPattern = parsed.tag ? __readEscapeRegex(parsed.tag) : "[A-Za-z][\\w:-]*";
          var openingRegex = new RegExp("<(" + tagPattern + ")(\\s[^>]*)?>", "gi");
          var elements = [];
          var match;
          while ((match = openingRegex.exec(owner._markup)) !== null) {
            var tagName = match[1];
            var openingTag = match[0];
            if (parsed.id && __readAttr(openingTag, "id") !== parsed.id) {
              continue;
            }
            if (parsed.className && __readAttr(openingTag, "class").split(/\s+/).indexOf(parsed.className) < 0) {
              continue;
            }
            if (parsed.attrName && !__readAttrMatches(__readAttr(openingTag, parsed.attrName), parsed.attrOperator, parsed.attrValue)) {
              continue;
            }
            var outerHTML = __readOuterHTMLAt(owner._markup, match.index, openingTag, tagName);
            if (parsed.containsOwn && __readStripTags(outerHTML).indexOf(parsed.containsOwn) < 0) {
              continue;
            }
            elements.push(__readElement(owner, outerHTML));
          }
          Object.defineProperty(elements, "size", {
            value: function() { return elements.length; }
          });
          Object.defineProperty(elements, "get", {
            value: function(index) { return elements[index]; }
          });
          Object.defineProperty(elements, "text", {
            value: function() { return elements.map(function(element) { return element.text(); }).join(" ").trim(); }
          });
          Object.defineProperty(elements, "html", {
            value: function() { return elements.map(function(element) { return element.html(); }).join(""); }
          });
          Object.defineProperty(elements, "outerHtml", {
            value: function() { return elements.map(function(element) { return element.outerHtml(); }).join(""); }
          });
          Object.defineProperty(elements, "attr", {
            value: function(name) { return elements[0] ? elements[0].attr(name) : ""; }
          });
          Object.defineProperty(elements, "remove", {
            value: function() {
              elements.forEach(function(element) { element.remove(); });
              return elements;
            }
          });
          Object.defineProperty(elements, "toJSON", {
            value: function() { return elements.outerHtml(); }
          });
          Object.defineProperty(elements, "toString", {
            value: function() { return elements.outerHtml(); }
          });
          return elements;
        }

        function __readJavaString(value, charset) {
          if (!(this instanceof __readJavaString)) {
            return new __readJavaString(value, charset);
          }
          if (value && typeof value.toByteArray === "function") {
            value = value.toByteArray();
          }
          if (Array.isArray(value)) {
            this._value = __readUTF8Decode(value);
          } else {
            this._value = value == null ? "" : String(value);
          }
        }
        __readJavaString.prototype.toString = function() { return this._value; };
        __readJavaString.prototype.valueOf = function() { return this._value; };
        __readJavaString.prototype.toJSON = function() { return this._value; };

        function __readJavaHashMap() {
          if (!(this instanceof __readJavaHashMap)) {
            return new __readJavaHashMap();
          }
          this._data = {};
        }
        __readJavaHashMap.prototype.put = function(key, value) {
          this._data[String(key)] = value;
          return value;
        };
        __readJavaHashMap.prototype.get = function(key) {
          return Object.prototype.hasOwnProperty.call(this._data, String(key)) ? this._data[String(key)] : null;
        };
        __readJavaHashMap.prototype.containsKey = function(key) {
          return Object.prototype.hasOwnProperty.call(this._data, String(key));
        };
        __readJavaHashMap.prototype.remove = function(key) {
          var value = this.get(key);
          delete this._data[String(key)];
          return value;
        };
        __readJavaHashMap.prototype.size = function() {
          return Object.keys(this._data).length;
        };
        __readJavaHashMap.prototype.toJSON = function() {
          return this._data;
        };
        __readJavaHashMap.prototype.toString = function() {
          return JSON.stringify(this._data);
        };

        function __readJavaArrayList() {
          var items = [];
          Object.defineProperty(items, "add", {
            value: function(value) {
              items.push(value);
              return true;
            }
          });
          Object.defineProperty(items, "get", {
            value: function(index) { return items[index]; }
          });
          Object.defineProperty(items, "size", {
            value: function() { return items.length; }
          });
          Object.defineProperty(items, "isEmpty", {
            value: function() { return items.length === 0; }
          });
          Object.defineProperty(items, "toArray", {
            value: function() { return items.slice(); }
          });
          return items;
        }

        var __readBase64Decoder = {
          decode: function(value) { return __readBase64DecodeBytes(value); }
        };
        var __readBase64Encoder = {
          encodeToString: function(value) {
            var bytes = Array.isArray(value) ? value : __readUTF8Encode(value == null ? "" : String(value));
            return __readBase64EncodeBytes(bytes);
          }
        };

        var org = {
          jsoup: {
            Jsoup: {
              parse: function(markup) {
                var document = {
                  _markup: markup == null ? "" : String(markup),
                  select: function(selector) { return __readSelect(document, selector); },
                  selectFirst: function(selector) {
                    var selected = __readSelect(document, selector);
                    return selected.length > 0 ? selected[0] : null;
                  },
                  text: function() { return __readStripTags(document._markup); },
                  html: function() { return document._markup; },
                  outerHtml: function() { return document._markup; },
                  toString: function() { return document._markup; },
                  toJSON: function() { return document._markup; }
                };
                return document;
              }
            }
          }
        };
        var Packages = {
          java: {
            lang: {
              String: __readJavaString,
              Thread: {
                sleep: function() { return null; }
              }
            },
            net: {
              URLEncoder: {
                encode: function(value) { return encodeURIComponent(String(value == null ? "" : value)); }
              },
              URLDecoder: {
                decode: function(value) { return decodeURIComponent(String(value == null ? "" : value)); }
              }
            },
            util: {
              ArrayList: __readJavaArrayList,
              HashMap: __readJavaHashMap,
              Base64: {
                getDecoder: function() { return __readBase64Decoder; },
                getEncoder: function() { return __readBase64Encoder; }
              }
            }
          },
          org: org
        };
        var __readGlobalObject = (function() { return this; })();
        if (__readGlobalObject) {
          __readGlobalObject.java = java;
          __readGlobalObject.org = org;
          __readGlobalObject.Packages = Packages;
          for (var __readVarName in vars) {
            if (/^[A-Za-z_$][A-Za-z0-9_$]*$/.test(__readVarName)
                && !Object.prototype.hasOwnProperty.call(__readGlobalObject, __readVarName)) {
              __readGlobalObject[__readVarName] = vars[__readVarName];
            }
          }
        }
        """#
    }
}

public struct JavaScriptRuleSandbox: Sendable {
    public static let defaultMaxScriptLength = 256 * 1024

    public var maxScriptLength: Int
    public var shim: AndroidRuleShim

    public init(maxScriptLength: Int = JavaScriptRuleSandbox.defaultMaxScriptLength, shim: AndroidRuleShim = AndroidRuleShim()) {
        self.maxScriptLength = maxScriptLength
        self.shim = shim
    }

    public func strings(
        script rawScript: String,
        input: JSONValue,
        context: RuleContext = RuleContext(),
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) throws -> [String] {
        let value = try evaluate(script: rawScript, input: input, context: context, ajaxHandler: ajaxHandler)
        switch value {
        case .array(let values):
            return values.compactMap { value in
                value.textValue ?? encodedString(value)
            }
        case .object:
            return [encodedString(value)]
        case .null:
            return []
        case .string, .number, .bool:
            return value.textValue.map { [$0] } ?? []
        }
    }

    public func evaluate(
        script rawScript: String,
        input: JSONValue,
        context: RuleContext = RuleContext(),
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) throws -> JSONValue {
        try evaluateResult(
            script: rawScript,
            input: input,
            context: context,
            ajaxHandler: ajaxHandler
        ).value
    }

    public func evaluateResult(
        script rawScript: String,
        input: JSONValue,
        context: RuleContext = RuleContext(),
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) throws -> JavaScriptRuleSandboxResult {
        let script = normalizedScript(rawScript)
        guard script.count <= maxScriptLength else {
            throw JavaScriptRuleError.scriptTooLarge(script.count)
        }

        do {
            return try run(script: script, input: input, context: context, mode: .expression, ajaxHandler: ajaxHandler)
        } catch JavaScriptRuleError.exception {
            return try run(script: script, input: input, context: context, mode: .statements, ajaxHandler: ajaxHandler)
        }
    }

    public func evaluateCallback(
        script rawScript: String,
        event: String,
        book: JSONValue? = nil,
        chapter: JSONValue? = nil,
        result: JSONValue? = nil,
        context: RuleContext = RuleContext(),
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) throws -> JSONValue {
        try evaluateCallbackResult(
            script: rawScript,
            event: event,
            book: book,
            chapter: chapter,
            result: result,
            context: context,
            ajaxHandler: ajaxHandler
        ).value
    }

    public func evaluateCallbackResult(
        script rawScript: String,
        event: String,
        book: JSONValue? = nil,
        chapter: JSONValue? = nil,
        result: JSONValue? = nil,
        context: RuleContext = RuleContext(),
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) throws -> JavaScriptRuleSandboxResult {
        let script = normalizedScript(rawScript)
        guard script.count <= maxScriptLength else {
            throw JavaScriptRuleError.scriptTooLarge(script.count)
        }

        let input = JSONValue.object([
            "event": .string(event),
            "result": result ?? .null,
            "book": book ?? .null,
            "chapter": chapter ?? .null
        ])
        do {
            return try run(
                script: script,
                input: input,
                context: context,
                mode: .expression,
                prelude: Self.callbackPreludeScript,
                ajaxHandler: ajaxHandler
            )
        } catch JavaScriptRuleError.exception {
            return try run(
                script: script,
                input: input,
                context: context,
                mode: .statements,
                prelude: Self.callbackPreludeScript,
                ajaxHandler: ajaxHandler
            )
        }
    }

    private enum EvaluationMode {
        case expression
        case statements
    }

    private func normalizedScript(_ rawScript: String) -> String {
        let trimmed = rawScript.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("@js:") {
            return String(trimmed.dropFirst("@js:".count))
        }
        if trimmed.lowercased().hasPrefix("js:") {
            return String(trimmed.dropFirst("js:".count))
        }
        if trimmed.lowercased().hasPrefix("<js>"),
           let endRange = trimmed.lowercased().range(of: "</js>") {
            let start = trimmed.index(trimmed.startIndex, offsetBy: "<js>".count)
            return String(trimmed[start..<endRange.lowerBound])
        }
        return trimmed
    }

    private func run(
        script: String,
        input: JSONValue,
        context: RuleContext,
        mode: EvaluationMode,
        prelude: String = "",
        ajaxHandler: JavaScriptAjaxHandler? = nil
    ) throws -> JavaScriptRuleSandboxResult {
        #if canImport(JavaScriptCore)
        guard let jsContext = JSContext() else {
            throw JavaScriptRuleError.unavailable
        }

        var exceptionMessage: String?
        jsContext.exceptionHandler = { _, exception in
            exceptionMessage = exception?.toString()
        }
        jsContext.setObject(jsonString(input), forKeyedSubscript: "__readInputJSON" as NSString)
        jsContext.setObject(script, forKeyedSubscript: "__readScript" as NSString)
        #if canImport(CryptoKit)
        let md5Encode: @convention(block) (String) -> String = { value in
            let digest = Insecure.MD5.hash(data: Data(value.utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        jsContext.setObject(md5Encode, forKeyedSubscript: "__readMD5Encode" as NSString)
        #endif
        if let ajaxHandler {
            let ajax: @convention(block) (String) -> String = { url in
                ajaxHandler(url)
            }
            jsContext.setObject(ajax, forKeyedSubscript: "__readAjax" as NSString)
        }
        let initialVariables = context.templateVariables
        jsContext.setObject(jsonString(.object(initialVariables.mapValues { .string($0) })), forKeyedSubscript: "__readVarsJSON" as NSString)
        jsContext.setObject(
            jsonString(context.rawResult.map(JSONValue.string) ?? .null),
            forKeyedSubscript: "__readRawResultJSON" as NSString
        )

        let wrappedScript = wrapper(script: script, mode: mode, prelude: prelude)
        guard let result = jsContext.evaluateScript(wrappedScript), exceptionMessage == nil else {
            throw JavaScriptRuleError.exception(exceptionMessage ?? "unknown JavaScript exception")
        }
        guard let json = result.toString() else {
            throw JavaScriptRuleError.nonJSONResult("JavaScript result was not serializable")
        }
        guard let data = json.data(using: .utf8) else {
            throw JavaScriptRuleError.nonJSONResult("JavaScript result was not UTF-8 JSON")
        }
        let envelope = try RoundTrip.decodeValue(data)
        guard
            let object = envelope.objectValue,
            let value = object["value"],
            let finalVariables = object["vars"]?.objectValue
        else {
            throw JavaScriptRuleError.nonJSONResult("JavaScript result envelope was not serializable")
        }
        syncChangedVariables(finalVariables, initialVariables: initialVariables, context: context)
        let logs = object["logs"]?.arrayValue?.compactMap(\.textValue) ?? []
        return JavaScriptRuleSandboxResult(value: value, logs: logs)
        #else
        throw JavaScriptRuleError.unavailable
        #endif
    }

    private func syncChangedVariables(
        _ finalVariables: [String: JSONValue],
        initialVariables: [String: String],
        context: RuleContext
    ) {
        for key in finalVariables.keys.sorted() {
            guard let value = finalVariables[key]?.textValue else {
                continue
            }
            if initialVariables[key] != value {
                context.put(key, value: value)
            }
        }
    }

    private static let callbackPreludeScript = #"""
    function __readCallbackObject(value) {
      var object = (value && typeof value === "object" && !Array.isArray(value)) ? value : {};
      object.getVariable = object.getVariable || function(key) {
        var normalizedKey = String(key);
        var buckets = [object.variable, object.variables, object.custom];
        for (var i = 0; i < buckets.length; i++) {
          var bucket = buckets[i];
          if (bucket && typeof bucket === "object" && bucket[normalizedKey] != null) {
            return String(bucket[normalizedKey]);
          }
        }
        return vars[normalizedKey] || "";
      };
      object.putVariable = object.putVariable || function(key, value) {
        vars[String(key)] = value == null ? "" : String(value);
        return "";
      };
      return object;
    }
    var event = input.event == null ? "" : String(input.event);
    var result = input.result == null ? null : input.result;
    var book = __readCallbackObject(input.book);
    var chapter = input.chapter == null ? null : __readCallbackObject(input.chapter);
    """#

    private func wrapper(script: String, mode: EvaluationMode, prelude: String = "") -> String {
        let body: String
        switch mode {
        case .expression:
            body = "var __value = (\(script));"
        case .statements:
            body = """
            var output = null;
            var __evalResult = eval(__readScript);
            var __value = typeof output !== "undefined" && output !== null ? output : (typeof __evalResult !== "undefined" ? __evalResult : result);
            """
        }

        return """
        (function() {
          var input = JSON.parse(__readInputJSON);
          function __readAndroidResult(value) {
            if (value && typeof value === "object") {
              var raw = JSON.stringify(value);
              try {
                Object.defineProperty(value, "toString", {
                  value: function() { return raw; },
                  enumerable: false
                });
                Object.defineProperty(value, "valueOf", {
                  value: function() { return raw; },
                  enumerable: false
                });
              } catch (_) {
                value.toString = function() { return raw; };
                value.valueOf = function() { return raw; };
              }
            }
            return value;
          }
          var rawResult = JSON.parse(__readRawResultJSON);
          var result = __readAndroidResult(rawResult == null ? input : rawResult);
          var src = rawResult == null ? (typeof input === "string" ? input : JSON.stringify(input)) : String(rawResult);
          var vars = JSON.parse(__readVarsJSON);
          var __readLogs = [];
          function __readStringForLog(value) {
            if (value == null) {
              return "null";
            }
            if (typeof value === "string") {
              return value;
            }
            try {
              return JSON.stringify(value);
            } catch (_) {
              return String(value);
            }
          }
          function __readLog(value) {
            var text = __readStringForLog(value);
            __readLogs.push(text);
            return value;
          }
          var console = {
            log: function() {
              var parts = [];
              for (var i = 0; i < arguments.length; i++) {
                parts.push(__readStringForLog(arguments[i]));
              }
              return __readLog(parts.join(" "));
            }
          };
          \(shim.bootstrapScript)
          \(prelude)
          \(body)
          return JSON.stringify({
            value: typeof __value === "undefined" ? null : __value,
            vars: vars,
            logs: __readLogs
          });
        })()
        """
    }

    private func jsonString(_ value: JSONValue) -> String {
        let data = (try? RoundTrip.encodeValue(value)) ?? Data("null".utf8)
        return String(data: data, encoding: .utf8) ?? "null"
    }

    private func encodedString(_ value: JSONValue) -> String {
        let data = (try? RoundTrip.encodeValue(value)) ?? Data("null".utf8)
        return String(data: data, encoding: .utf8) ?? "null"
    }
}
