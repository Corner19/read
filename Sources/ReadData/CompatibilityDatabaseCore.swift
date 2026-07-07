import Foundation
import GRDB
import ReadCompatibility
import ReadPurify
import ReadSourceEngine
import ReadSpeech

public struct CompatibilityDatabase: Sendable {
    public let path: String

    public init(path: String) {
        self.path = path
    }

    public func openQueue() throws -> DatabaseQueue {
        let queue = try DatabaseQueue(path: path)
        try Self.migrator.migrate(queue)
        return queue
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("create raw compatibility assets") { db in
            try db.execute(sql: """
                CREATE TABLE book_sources (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    source_url TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE tts_engines (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE replace_rules (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    rule_order INTEGER NOT NULL DEFAULT 0,
                    enabled INTEGER NOT NULL DEFAULT 1,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE android_backups (
                    id TEXT PRIMARY KEY NOT NULL,
                    raw_json TEXT NOT NULL,
                    created_at TEXT,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
        }
        migrator.registerMigration("create source cookies") { db in
            try db.execute(sql: """
                CREATE TABLE source_cookies (
                    source_id TEXT NOT NULL,
                    name TEXT NOT NULL,
                    value TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    PRIMARY KEY (source_id, name)
                )
                """)
        }
        migrator.registerMigration("create android backup files") { db in
            try db.execute(sql: """
                CREATE TABLE android_backup_files (
                    backup_id TEXT NOT NULL,
                    path TEXT NOT NULL,
                    body_base64 TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    PRIMARY KEY (backup_id, path)
                )
                """)
        }
        migrator.registerMigration("create bookshelf") { db in
            try db.execute(sql: """
                CREATE TABLE bookshelf_groups (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT NOT NULL,
                    sort_order INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE shelf_books (
                    id TEXT PRIMARY KEY NOT NULL,
                    title TEXT NOT NULL,
                    author TEXT,
                    source_id TEXT,
                    source_name TEXT,
                    book_url TEXT,
                    group_id TEXT,
                    is_pinned INTEGER NOT NULL DEFAULT 0,
                    custom_order INTEGER NOT NULL DEFAULT 0,
                    latest_chapter_title TEXT,
                    book_updated_at TEXT,
                    last_read_at TEXT,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX shelf_books_group_idx ON shelf_books(group_id, is_pinned, custom_order)")
            try db.execute(sql: "CREATE INDEX shelf_books_source_idx ON shelf_books(source_id, book_url)")
        }
        migrator.registerMigration("add shelf book android metadata") { db in
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN kind TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN cover_url TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN intro TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN word_count TEXT")
        }
        migrator.registerMigration("add shelf book android custom metadata") { db in
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN custom_cover_url TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN custom_intro TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN custom_tag TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN can_update INTEGER")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN read_config_json TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN variable_json TEXT")
            try db.execute(sql: "ALTER TABLE shelf_books ADD COLUMN raw_android_json TEXT")
        }
        migrator.registerMigration("create reader bookmarks") { db in
            try db.execute(sql: """
                CREATE TABLE reader_bookmarks (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_title TEXT,
                    book_author TEXT,
                    chapter_index INTEGER NOT NULL DEFAULT 0,
                    chapter_position INTEGER NOT NULL DEFAULT 0,
                    chapter_name TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE INDEX reader_bookmarks_book_idx
                ON reader_bookmarks(book_title, book_author, chapter_index, chapter_position)
                """)
        }
        migrator.registerMigration("create reader progress") { db in
            try db.execute(sql: """
                CREATE TABLE reader_progress (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_title TEXT,
                    book_author TEXT,
                    chapter_index INTEGER NOT NULL DEFAULT 0,
                    chapter_position INTEGER NOT NULL DEFAULT 0,
                    chapter_title TEXT,
                    read_at TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE INDEX reader_progress_book_idx
                ON reader_progress(book_title, book_author, chapter_index, chapter_position)
                """)
        }
        migrator.registerMigration("create text toc rules") { db in
            try db.execute(sql: """
                CREATE TABLE text_toc_rules (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    rule TEXT,
                    example TEXT,
                    serial_number INTEGER NOT NULL DEFAULT 0,
                    enabled INTEGER NOT NULL DEFAULT 1,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX text_toc_rules_order_idx ON text_toc_rules(enabled, serial_number, name, id)")
        }
        migrator.registerMigration("create dictionary rules") { db in
            try db.execute(sql: """
                CREATE TABLE dictionary_rules (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    url_rule TEXT,
                    show_rule TEXT,
                    sort_number INTEGER NOT NULL DEFAULT 0,
                    enabled INTEGER NOT NULL DEFAULT 1,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX dictionary_rules_order_idx ON dictionary_rules(enabled, sort_number, name, id)")
        }
        migrator.registerMigration("create search history entries") { db in
            try db.execute(sql: """
                CREATE TABLE search_history_entries (
                    id TEXT PRIMARY KEY NOT NULL,
                    keyword TEXT,
                    source_id TEXT,
                    source_name TEXT,
                    searched_at TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX search_history_keyword_idx ON search_history_entries(keyword, searched_at)")
        }
        migrator.registerMigration("create source search hits") { db in
            try db.execute(sql: """
                CREATE TABLE source_search_hits (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_name TEXT NOT NULL,
                    author TEXT,
                    source_id TEXT NOT NULL,
                    source_name TEXT,
                    source_group TEXT,
                    source_order INTEGER NOT NULL DEFAULT 0,
                    result_order INTEGER NOT NULL DEFAULT 0,
                    latest_chapter_title TEXT,
                    book_url TEXT,
                    raw_json TEXT NOT NULL,
                    searched_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX source_search_hits_book_idx ON source_search_hits(book_name, author, searched_at)")
            try db.execute(sql: "CREATE INDEX source_search_hits_source_idx ON source_search_hits(source_id, source_group)")
        }
        migrator.registerMigration("create rule subscriptions") { db in
            try db.execute(sql: """
                CREATE TABLE rule_subscriptions (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    url TEXT,
                    rule_type INTEGER NOT NULL DEFAULT 0,
                    custom_order INTEGER NOT NULL DEFAULT 0,
                    auto_update INTEGER NOT NULL DEFAULT 0,
                    update_time TEXT,
                    source_url TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX rule_subscriptions_order_idx ON rule_subscriptions(rule_type, custom_order, name, id)")
            try db.execute(sql: "CREATE INDEX rule_subscriptions_url_idx ON rule_subscriptions(url)")
        }
        migrator.registerMigration("create rss star entries") { db in
            try db.execute(sql: """
                CREATE TABLE rss_star_entries (
                    id TEXT PRIMARY KEY NOT NULL,
                    origin TEXT,
                    link TEXT,
                    title TEXT,
                    group_name TEXT,
                    star_time TEXT,
                    entry_type INTEGER NOT NULL DEFAULT 0,
                    dur_pos INTEGER NOT NULL DEFAULT 0,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX rss_star_origin_idx ON rss_star_entries(origin, star_time, title)")
            try db.execute(sql: "CREATE INDEX rss_star_group_idx ON rss_star_entries(group_name, entry_type, title)")
        }
        migrator.registerMigration("create server configs") { db in
            try db.execute(sql: """
                CREATE TABLE server_configs (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    server_type TEXT NOT NULL DEFAULT 'WEBDAV',
                    sort_number INTEGER NOT NULL DEFAULT 0,
                    webdav_url TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX server_configs_order_idx ON server_configs(server_type, sort_number, name, id)")
            try db.execute(sql: "CREATE INDEX server_configs_webdav_idx ON server_configs(webdav_url)")
        }
        migrator.registerMigration("create direct link upload rules") { db in
            try db.execute(sql: """
                CREATE TABLE direct_link_upload_rules (
                    id TEXT PRIMARY KEY NOT NULL,
                    upload_url TEXT,
                    download_url_rule TEXT,
                    summary TEXT,
                    compress INTEGER NOT NULL DEFAULT 0,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX direct_link_upload_rules_url_idx ON direct_link_upload_rules(upload_url)")
        }
        migrator.registerMigration("create cover rules") { db in
            try db.execute(sql: """
                CREATE TABLE cover_rules (
                    id TEXT PRIMARY KEY NOT NULL,
                    search_url TEXT,
                    cover_rule TEXT,
                    enabled INTEGER NOT NULL DEFAULT 1,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX cover_rules_url_idx ON cover_rules(search_url, enabled)")
        }
        migrator.registerMigration("create android preference files") { db in
            try db.execute(sql: """
                CREATE TABLE android_preference_files (
                    file_name TEXT PRIMARY KEY NOT NULL,
                    entry_count INTEGER NOT NULL DEFAULT 0,
                    keys_json TEXT NOT NULL,
                    raw_xml TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
        }
        migrator.registerMigration("create keyboard assists") { db in
            try db.execute(sql: """
                CREATE TABLE keyboard_assists (
                    id TEXT PRIMARY KEY NOT NULL,
                    assist_type INTEGER NOT NULL DEFAULT 0,
                    key_text TEXT,
                    value_text TEXT,
                    serial_number INTEGER NOT NULL DEFAULT 0,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX keyboard_assists_order_idx ON keyboard_assists(assist_type, serial_number, key_text)")
        }
        migrator.registerMigration("create update queue") { db in
            try db.execute(sql: """
                CREATE TABLE book_update_queue (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_id TEXT NOT NULL,
                    priority INTEGER NOT NULL DEFAULT 0,
                    status TEXT NOT NULL,
                    enqueued_at TEXT NOT NULL,
                    started_at TEXT,
                    finished_at TEXT,
                    message TEXT,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE book_update_logs (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_id TEXT NOT NULL,
                    status TEXT NOT NULL,
                    old_latest_chapter_title TEXT,
                    new_latest_chapter_title TEXT,
                    checked_at TEXT NOT NULL,
                    message TEXT
                )
                """)
            try db.execute(sql: "CREATE INDEX book_update_queue_status_idx ON book_update_queue(status, priority, enqueued_at)")
            try db.execute(sql: "CREATE INDEX book_update_logs_book_idx ON book_update_logs(book_id, checked_at)")
        }
        migrator.registerMigration("create chapter cache") { db in
            try db.execute(sql: """
                CREATE TABLE chapter_cache_queue (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_id TEXT NOT NULL,
                    source_id TEXT,
                    chapter_url TEXT NOT NULL,
                    chapter_title TEXT,
                    priority INTEGER NOT NULL DEFAULT 0,
                    status TEXT NOT NULL,
                    retry_count INTEGER NOT NULL DEFAULT 0,
                    enqueued_at TEXT NOT NULL,
                    started_at TEXT,
                    finished_at TEXT,
                    message TEXT,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE chapter_cache (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_id TEXT NOT NULL,
                    source_id TEXT,
                    chapter_url TEXT NOT NULL,
                    chapter_title TEXT,
                    content_type TEXT NOT NULL,
                    text TEXT NOT NULL,
                    image_urls_json TEXT NOT NULL,
                    cached_at TEXT NOT NULL,
                    byte_count INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX chapter_cache_queue_status_idx ON chapter_cache_queue(status, priority, enqueued_at)")
            try db.execute(sql: "CREATE INDEX chapter_cache_book_idx ON chapter_cache(book_id, chapter_url)")
            try db.execute(sql: "CREATE INDEX chapter_cache_source_idx ON chapter_cache(source_id, cached_at)")
        }
        migrator.registerMigration("create reader appearance configs") { db in
            try db.execute(sql: """
                CREATE TABLE reader_appearance_configs (
                    id TEXT PRIMARY KEY NOT NULL,
                    kind TEXT NOT NULL,
                    name TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX reader_appearance_kind_idx ON reader_appearance_configs(kind, name, id)")
        }
        migrator.registerMigration("create reader font assets") { db in
            try db.execute(sql: """
                CREATE TABLE reader_font_assets (
                    id TEXT PRIMARY KEY NOT NULL,
                    display_name TEXT NOT NULL,
                    file_name TEXT NOT NULL,
                    format TEXT NOT NULL,
                    content_type TEXT,
                    body_base64 TEXT NOT NULL,
                    byte_count INTEGER NOT NULL,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX reader_font_assets_name_idx ON reader_font_assets(display_name, file_name, id)")
        }
        migrator.registerMigration("create image cache") { db in
            try db.execute(sql: """
                CREATE TABLE image_cache (
                    id TEXT PRIMARY KEY NOT NULL,
                    source_id TEXT,
                    url TEXT NOT NULL UNIQUE,
                    content_type TEXT,
                    body_base64 TEXT NOT NULL,
                    byte_count INTEGER NOT NULL,
                    cached_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX image_cache_source_idx ON image_cache(source_id, cached_at)")
            try db.execute(sql: "CREATE INDEX image_cache_cached_at_idx ON image_cache(cached_at)")
        }
        migrator.registerMigration("create local books and subscriptions") { db in
            try db.execute(sql: """
                CREATE TABLE local_books (
                    id TEXT PRIMARY KEY NOT NULL,
                    title TEXT NOT NULL,
                    author TEXT,
                    format TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE local_book_chapters (
                    book_id TEXT NOT NULL,
                    chapter_order INTEGER NOT NULL,
                    title TEXT NOT NULL,
                    href TEXT,
                    content_text TEXT NOT NULL,
                    image_urls_json TEXT NOT NULL,
                    PRIMARY KEY (book_id, chapter_order)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE subscription_sources (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    url TEXT,
                    kind TEXT NOT NULL,
                    enabled INTEGER NOT NULL DEFAULT 1,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX local_book_chapters_book_idx ON local_book_chapters(book_id, chapter_order)")
            try db.execute(sql: "CREATE INDEX subscription_sources_kind_idx ON subscription_sources(kind, enabled, name)")
        }
        migrator.registerMigration("add local book metadata") { db in
            try db.execute(sql: "ALTER TABLE local_books ADD COLUMN metadata_json TEXT")
        }
        migrator.registerMigration("add local book chapter anchors") { db in
            try db.execute(sql: "ALTER TABLE local_book_chapters ADD COLUMN anchor_offsets_json TEXT")
        }
        migrator.registerMigration("create subscription feed items") { db in
            try db.execute(sql: """
                CREATE TABLE subscription_feed_items (
                    id TEXT PRIMARY KEY NOT NULL,
                    source_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    url TEXT,
                    summary TEXT,
                    published_at TEXT,
                    fetched_at TEXT NOT NULL,
                    is_read INTEGER NOT NULL DEFAULT 0,
                    read_at TEXT,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE subscription_refresh_queue (
                    id TEXT PRIMARY KEY NOT NULL,
                    source_id TEXT NOT NULL,
                    priority INTEGER NOT NULL DEFAULT 0,
                    status TEXT NOT NULL,
                    enqueued_at TEXT NOT NULL,
                    started_at TEXT,
                    finished_at TEXT,
                    message TEXT,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: """
                CREATE TABLE subscription_refresh_logs (
                    id TEXT PRIMARY KEY NOT NULL,
                    source_id TEXT NOT NULL,
                    status TEXT NOT NULL,
                    item_count INTEGER NOT NULL DEFAULT 0,
                    new_item_count INTEGER NOT NULL DEFAULT 0,
                    checked_at TEXT NOT NULL,
                    message TEXT
                )
                """)
            try db.execute(sql: "CREATE INDEX subscription_feed_items_source_idx ON subscription_feed_items(source_id, is_read, fetched_at)")
            try db.execute(sql: "CREATE INDEX subscription_feed_items_url_idx ON subscription_feed_items(source_id, url)")
            try db.execute(sql: "CREATE INDEX subscription_refresh_queue_status_idx ON subscription_refresh_queue(status, priority, enqueued_at)")
            try db.execute(sql: "CREATE INDEX subscription_refresh_logs_source_idx ON subscription_refresh_logs(source_id, checked_at)")
        }
        migrator.registerMigration("create webdav configs") { db in
            try db.execute(sql: """
                CREATE TABLE webdav_configs (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    base_url TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX webdav_configs_url_idx ON webdav_configs(base_url)")
        }
        migrator.registerMigration("create app settings") { db in
            try db.execute(sql: """
                CREATE TABLE app_settings (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX app_settings_name_idx ON app_settings(name)")
        }
        migrator.registerMigration("create source switch history") { db in
            try db.execute(sql: """
                CREATE TABLE source_switch_history (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_id TEXT NOT NULL,
                    book_title TEXT NOT NULL,
                    author TEXT,
                    from_source_id TEXT,
                    to_source_id TEXT,
                    switched_at TEXT NOT NULL,
                    raw_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX source_switch_history_book_idx ON source_switch_history(book_id, switched_at)")
            try db.execute(sql: "CREATE INDEX source_switch_history_source_idx ON source_switch_history(from_source_id, to_source_id)")
        }
        migrator.registerMigration("create shelf book chapters") { db in
            try db.execute(sql: """
                CREATE TABLE shelf_book_chapters (
                    id TEXT PRIMARY KEY NOT NULL,
                    book_id TEXT NOT NULL,
                    source_id TEXT,
                    chapter_url TEXT,
                    chapter_title TEXT NOT NULL,
                    chapter_order INTEGER NOT NULL DEFAULT 0,
                    cached_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
                """)
            try db.execute(sql: "CREATE INDEX shelf_book_chapters_book_idx ON shelf_book_chapters(book_id, chapter_order, id)")
            try db.execute(sql: "CREATE INDEX shelf_book_chapters_source_idx ON shelf_book_chapters(source_id, book_id)")
        }
        migrator.registerMigration("add shelf book chapter metadata") { db in
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN is_volume INTEGER NOT NULL DEFAULT 0")
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN is_vip INTEGER NOT NULL DEFAULT 0")
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN is_pay INTEGER NOT NULL DEFAULT 0")
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN chapter_tag TEXT")
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN word_count TEXT")
        }
        migrator.registerMigration("add shelf book chapter android extras") { db in
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN chapter_variable_json TEXT")
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN img_url TEXT")
        }
        migrator.registerMigration("add shelf book chapter base url") { db in
            try db.execute(sql: "ALTER TABLE shelf_book_chapters ADD COLUMN base_url TEXT")
        }
        migrator.registerMigration("add image click urls") { db in
            try db.execute(sql: "ALTER TABLE chapter_cache ADD COLUMN image_click_urls_json TEXT NOT NULL DEFAULT '[]'")
            try db.execute(sql: "ALTER TABLE local_book_chapters ADD COLUMN image_click_urls_json TEXT NOT NULL DEFAULT '[]'")
        }
        return migrator
    }
}
