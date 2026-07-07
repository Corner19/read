import Foundation
import ReadCompatibility

public struct SourceExploreItem: Codable, Equatable, Sendable {
    public var title: String
    public var url: String?
    public var kind: String?
    public var coverURL: String?
    public var intro: String?
    public var sectionTitle: String?
    public var style: String?

    public init(
        title: String,
        url: String? = nil,
        kind: String? = nil,
        coverURL: String? = nil,
        intro: String? = nil,
        sectionTitle: String? = nil,
        style: String? = nil
    ) {
        self.title = title
        self.url = url
        self.kind = kind
        self.coverURL = coverURL
        self.intro = intro
        self.sectionTitle = sectionTitle
        self.style = style
    }
}

public struct SourceExploreCategory: Codable, Equatable, Sendable {
    public var title: String
    public var url: String?
    public var style: String?
    public var children: [SourceExploreCategory]

    public init(
        title: String,
        url: String? = nil,
        style: String? = nil,
        children: [SourceExploreCategory] = []
    ) {
        self.title = title
        self.url = url
        self.style = style
        self.children = children
    }
}

public struct SourceExploreTab: Codable, Equatable, Sendable {
    public var title: String
    public var url: String?
    public var style: String?
    public var categories: [SourceExploreCategory]

    public init(
        title: String,
        url: String? = nil,
        style: String? = nil,
        categories: [SourceExploreCategory] = []
    ) {
        self.title = title
        self.url = url
        self.style = style
        self.categories = categories
    }
}

public struct SourceExplorePage: Codable, Equatable, Sendable {
    public var items: [SourceExploreItem]
    public var sectionTitle: String?
    public var nextPageURL: String?
    public var tabs: [SourceExploreTab]
    public var categories: [SourceExploreCategory]
    public var style: String?

    public init(
        items: [SourceExploreItem],
        sectionTitle: String? = nil,
        nextPageURL: String? = nil,
        tabs: [SourceExploreTab] = [],
        categories: [SourceExploreCategory] = [],
        style: String? = nil
    ) {
        self.items = items
        self.sectionTitle = sectionTitle
        self.nextPageURL = nextPageURL
        self.tabs = tabs
        self.categories = categories
        self.style = style
    }

    public static func merged(
        _ pages: [SourceExplorePage],
        unresolvedNextPageURL: String? = nil
    ) -> SourceExplorePage {
        SourceExplorePage(
            items: pages.flatMap(\.items),
            sectionTitle: pages.compactMap(\.sectionTitle).first,
            nextPageURL: unresolvedNextPageURL,
            tabs: pages.first { !$0.tabs.isEmpty }?.tabs ?? [],
            categories: pages.first { !$0.categories.isEmpty }?.categories ?? [],
            style: pages.compactMap(\.style).first
        )
    }
}

public struct SourceExploreNormalizer: Sendable {
    private let listEvaluator: SourceListRuleEvaluator
    private let evaluator: RuleEvaluator

    public init(ajaxHandler: JavaScriptAjaxHandler? = nil) {
        self.listEvaluator = SourceListRuleEvaluator(ajaxHandler: ajaxHandler)
        self.evaluator = RuleEvaluator(ajaxHandler: ajaxHandler)
    }

    public func items(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> [SourceExploreItem] {
        try page(source: source, response: response, context: context).items
    }

    public func page(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> SourceExplorePage {
        let rules = source.raw["ruleExplore"]?.objectValue
            ?? source.raw["ruleDiscover"]?.objectValue
            ?? source.raw["ruleExploreList"]?.objectValue
        guard let rules else {
            throw SourceRuleError.missingRule("ruleExplore")
        }

        let pageTabs = try tabs(from: response, rules: rules, context: context)
        let pageCategories = try categories(from: response, rules: rules, context: context)

        let pageItems: [SourceExploreItem]
        if let listRule = firstString(fields: ["exploreList", "bookList", "list", "items"], in: rules) {
            let values = try listEvaluator.values(in: response, rule: listRule, context: context)
            pageItems = try values.compactMap { value in
                let title = try readFirst(fields: ["title", "name", "bookName"], from: value, rules: rules, context: context)
                guard let title else {
                    return nil
                }
                return SourceExploreItem(
                    title: title,
                    url: try readFirst(fields: ["url", "bookUrl", "href"], from: value, rules: rules, context: context),
                    kind: try readFirst(fields: ["kind", "category"], from: value, rules: rules, context: context),
                    coverURL: try readFirst(fields: ["coverUrl", "coverURL", "cover"], from: value, rules: rules, context: context),
                    intro: try readFirst(fields: ["intro", "description"], from: value, rules: rules, context: context),
                    sectionTitle: try readFirst(
                        fields: ["itemSectionTitle", "sectionTitle", "section", "groupTitle", "header"],
                        from: value,
                        rules: rules,
                        context: context
                    ),
                    style: try readFirst(
                        fields: ["itemStyle", "style", "layout", "displayStyle", "discoverStyle"],
                        from: value,
                        rules: rules,
                        context: context
                    )
                )
            }
        } else if pageTabs.isEmpty && pageCategories.isEmpty {
            throw SourceRuleError.missingRule("ruleExplore.exploreList")
        } else {
            pageItems = []
        }

        let sectionTitle = try readFirst(
            fields: ["pageSectionTitle", "sectionTitle", "section", "groupTitle", "header"],
            from: response,
            rules: rules,
            context: context
        )
        return SourceExplorePage(
            items: pageItems.map { item in
                var item = item
                item.sectionTitle = item.sectionTitle ?? sectionTitle
                return item
            },
            sectionTitle: sectionTitle,
            nextPageURL: try readFirst(
                fields: ["nextExploreUrl", "nextExploreURL", "nextDiscoverUrl", "nextUrl", "nextPage"],
                from: response,
                rules: rules,
                context: context
            ),
            tabs: pageTabs,
            categories: pageCategories,
            style: try readFirst(
                fields: ["pageStyle", "style", "layout", "displayStyle", "discoverStyle"],
                from: response,
                rules: rules,
                context: context
            )
        )
    }

    private func tabs(
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> [SourceExploreTab] {
        try values(
            fields: ["tabList", "tabs", "exploreTabs", "discoverTabs"],
            from: root,
            rules: rules,
            context: context
        ).compactMap { value in
            guard let title = try readFirst(fields: ["tabTitle", "title", "name"], from: value, rules: rules, context: context) else {
                return nil
            }
            return SourceExploreTab(
                title: title,
                url: try readFirst(fields: ["tabUrl", "tabURL", "url", "href", "exploreUrl"], from: value, rules: rules, context: context),
                style: try readFirst(fields: ["tabStyle", "style", "layout", "displayStyle", "discoverStyle"], from: value, rules: rules, context: context),
                categories: try categories(from: value, rules: rules, context: context)
            )
        }
    }

    private func categories(
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> [SourceExploreCategory] {
        try values(
            fields: ["categoryList", "categories", "classifyList", "groups"],
            from: root,
            rules: rules,
            context: context
        ).compactMap { value in
            try category(from: value, rules: rules, context: context)
        }
    }

    private func childCategories(
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> [SourceExploreCategory] {
        try values(
            fields: ["categoryChildren", "children", "childList", "subCategories", "subCategoryList", "subList"],
            from: root,
            rules: rules,
            context: context
        ).compactMap { value in
            try category(from: value, rules: rules, context: context)
        }
    }

    private func category(
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> SourceExploreCategory? {
        guard let title = try readFirst(fields: ["categoryTitle", "title", "name"], from: root, rules: rules, context: context) else {
            return nil
        }
        return SourceExploreCategory(
            title: title,
            url: try readFirst(fields: ["categoryUrl", "categoryURL", "url", "href", "exploreUrl"], from: root, rules: rules, context: context),
            style: try readFirst(fields: ["categoryStyle", "style", "layout", "displayStyle", "discoverStyle"], from: root, rules: rules, context: context),
            children: try childCategories(from: root, rules: rules, context: context)
        )
    }

    private func values(
        fields: [String],
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> [JSONValue] {
        guard let rule = firstString(fields: fields, in: rules) else {
            return []
        }
        return try listEvaluator.values(in: root, rule: rule, context: context)
    }

    private func readFirst(
        fields: [String],
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> String? {
        for field in fields {
            guard let rule = rules[field]?.stringValue else {
                continue
            }
            if let value = DirectRuleFieldReader.firstString(rule: rule, acceptedFields: fields, root: root) {
                return value
            }
            if DirectRuleFieldReader.strings(rule: rule, acceptedFields: fields, root: root) != nil {
                continue
            }
            if let value = try evaluator.firstString(in: root, rule: rule, context: context) {
                return value
            }
        }
        return nil
    }

    private func firstString(fields: [String], in rules: [String: JSONValue]) -> String? {
        for field in fields {
            if let value = rules[field]?.stringValue {
                return value
            }
        }
        return nil
    }
}
