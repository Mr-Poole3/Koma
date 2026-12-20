import Foundation

// MARK: - Bangumi Metadata Models

struct AnimeSubject: Codable, Equatable {
    let id: Int
    let name: String
    let nameCN: String
    let summary: String
    let imageURL: String
    let score: Double
    let airDate: String
    let epsCount: Int
    let weekday: Int // 1..7 (Mon..Sun), 0 if unknown

    var displayTitle: String {
        let cn = nameCN.trimmingCharacters(in: .whitespacesAndNewlines)
        return cn.isEmpty ? name : cn
    }

    var searchKeywords: [String] {
        var list: [String] = []
        let cn = nameCN.trimmingCharacters(in: .whitespacesAndNewlines)
        let orig = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cn.isEmpty { list.append(cn) }
        if !orig.isEmpty && orig != cn { list.append(orig) }
        return list
    }
}

struct AnimeEpisodeMeta: Codable, Equatable {
    let id: Int
    let sort: Double
    let name: String
    let nameCN: String

    var displayName: String {
        let epNum = sort.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(sort))" : "\(sort)"
        let title = nameCN.isEmpty ? name : nameCN
        return title.isEmpty ? "第\(epNum)话" : "第\(epNum)话 \(title)"
    }
}

// MARK: - KazumiRules Schema Models

struct AnimeRuleSummary: Codable, Equatable {
    let name: String
    let version: String
    let useNativePlayer: Bool
    let antiCrawlerEnabled: Bool
    let author: String
    let lastUpdate: Int64

    enum CodingKeys: String, CodingKey {
        case name, version, useNativePlayer, antiCrawlerEnabled, author, lastUpdate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1.0"
        useNativePlayer = try c.decodeIfPresent(Bool.self, forKey: .useNativePlayer) ?? true
        antiCrawlerEnabled = try c.decodeIfPresent(Bool.self, forKey: .antiCrawlerEnabled) ?? false
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        lastUpdate = try c.decodeIfPresent(Int64.self, forKey: .lastUpdate) ?? 0
    }
}

struct AnimeApiRequestConfig: Codable, Equatable {
    let method: String
    let url: String
    let headers: [String: String]
    let query: [String: String]

    init(method: String = "GET", url: String = "", headers: [String: String] = [:], query: [String: String] = [:]) {
        self.method = method
        self.url = url
        self.headers = headers
        self.query = query
    }

    enum CodingKeys: String, CodingKey {
        case method, url, headers, query
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        method = (try c.decodeIfPresent(String.self, forKey: .method) ?? "GET").uppercased()
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        headers = try c.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
        query = try c.decodeIfPresent([String: String].self, forKey: .query) ?? [:]
    }
}

struct AnimeSearchApiConfig: Codable, Equatable {
    let request: AnimeApiRequestConfig
    let listPath: String
    let namePath: String
    let sourcePath: String

    enum CodingKeys: String, CodingKey {
        case request, listPath, namePath, sourcePath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        request = try c.decodeIfPresent(AnimeApiRequestConfig.self, forKey: .request) ?? AnimeApiRequestConfig()
        listPath = try c.decodeIfPresent(String.self, forKey: .listPath) ?? ""
        namePath = try c.decodeIfPresent(String.self, forKey: .namePath) ?? ""
        sourcePath = try c.decodeIfPresent(String.self, forKey: .sourcePath) ?? ""
    }
}

struct AnimeChapterApiConfig: Codable, Equatable {
    let request: AnimeApiRequestConfig
    let format: String
    let roadNamesPath: String
    let roadEpisodesPath: String
    let roadSeparator: String
    let episodeSeparator: String
    let fieldSeparator: String

    enum CodingKeys: String, CodingKey {
        case request, format, roadNamesPath, roadEpisodesPath, roadSeparator, episodeSeparator, fieldSeparator
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        request = try c.decodeIfPresent(AnimeApiRequestConfig.self, forKey: .request) ?? AnimeApiRequestConfig()
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? "delimited"
        roadNamesPath = try c.decodeIfPresent(String.self, forKey: .roadNamesPath) ?? ""
        roadEpisodesPath = try c.decodeIfPresent(String.self, forKey: .roadEpisodesPath) ?? ""
        roadSeparator = try c.decodeIfPresent(String.self, forKey: .roadSeparator) ?? "$$$"
        episodeSeparator = try c.decodeIfPresent(String.self, forKey: .episodeSeparator) ?? "#"
        fieldSeparator = try c.decodeIfPresent(String.self, forKey: .fieldSeparator) ?? "$"
    }
}

struct AnimeRule: Codable, Equatable {
    let api: String
    let type: String
    let name: String
    let version: String
    let muliSources: Bool
    let useWebview: Bool
    let useNativePlayer: Bool
    let usePost: Bool
    let useLegacyParser: Bool
    let adBlocker: Bool
    let userAgent: String
    let baseURL: String
    let searchURL: String
    let searchList: String
    let searchName: String
    let searchResult: String
    let chapterRoads: String
    let chapterResult: String
    let referer: String
    let searchMode: String
    let chapterMode: String
    let searchApiConfig: AnimeSearchApiConfig?
    let chapterApiConfig: AnimeChapterApiConfig?

    var isApiSearch: Bool { searchMode.lowercased() == "api" && searchApiConfig != nil }
    var isApiChapter: Bool { chapterMode.lowercased() == "api" && chapterApiConfig != nil }

    enum CodingKeys: String, CodingKey {
        case api, type, name, version, muliSources, useWebview, useNativePlayer
        case usePost, useLegacyParser, adBlocker, userAgent, baseURL, searchURL
        case searchList, searchName, searchResult, chapterRoads, chapterResult
        case referer, searchMode, chapterMode, searchApiConfig, chapterApiConfig
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .api) {
            api = s
        } else if let n = try? c.decode(Int.self, forKey: .api) {
            api = "\(n)"
        } else {
            api = "1"
        }
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "anime"
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1.0"
        muliSources = try c.decodeIfPresent(Bool.self, forKey: .muliSources) ?? true
        useWebview = try c.decodeIfPresent(Bool.self, forKey: .useWebview) ?? true
        useNativePlayer = try c.decodeIfPresent(Bool.self, forKey: .useNativePlayer) ?? true
        usePost = try c.decodeIfPresent(Bool.self, forKey: .usePost) ?? false
        useLegacyParser = try c.decodeIfPresent(Bool.self, forKey: .useLegacyParser) ?? false
        adBlocker = try c.decodeIfPresent(Bool.self, forKey: .adBlocker) ?? true
        userAgent = try c.decodeIfPresent(String.self, forKey: .userAgent) ?? ""
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        searchURL = try c.decodeIfPresent(String.self, forKey: .searchURL) ?? ""
        searchList = try c.decodeIfPresent(String.self, forKey: .searchList) ?? ""
        searchName = try c.decodeIfPresent(String.self, forKey: .searchName) ?? ""
        searchResult = try c.decodeIfPresent(String.self, forKey: .searchResult) ?? ""
        chapterRoads = try c.decodeIfPresent(String.self, forKey: .chapterRoads) ?? ""
        chapterResult = try c.decodeIfPresent(String.self, forKey: .chapterResult) ?? ""
        referer = try c.decodeIfPresent(String.self, forKey: .referer) ?? ""
        searchMode = try c.decodeIfPresent(String.self, forKey: .searchMode) ?? "xpath"
        chapterMode = try c.decodeIfPresent(String.self, forKey: .chapterMode) ?? "xpath"
        searchApiConfig = try c.decodeIfPresent(AnimeSearchApiConfig.self, forKey: .searchApiConfig)
        chapterApiConfig = try c.decodeIfPresent(AnimeChapterApiConfig.self, forKey: .chapterApiConfig)
    }
}

// MARK: - Playback & Rule Execution Results

struct AnimeSourceMatch: Equatable {
    let ruleName: String
    let title: String
    let detailURL: String
}

struct AnimeSourceEpisode: Equatable {
    let name: String
    let url: String
}

struct AnimeRoad: Equatable {
    let name: String
    let episodes: [AnimeSourceEpisode]
}

// MARK: - Persistent Favorites & History

struct AnimeFavoriteItem: Codable, Equatable {
    let subject: AnimeSubject
    let addedAt: TimeInterval
}

struct AnimeHistoryItem: Codable, Equatable {
    let subject: AnimeSubject
    let ruleName: String
    let detailURL: String
    let roadIndex: Int
    let episodeIndex: Int
    let episodeName: String
    let positionSeconds: Double
    let durationSeconds: Double
    let updatedAt: TimeInterval
}
