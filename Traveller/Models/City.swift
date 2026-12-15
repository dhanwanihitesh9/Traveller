import Foundation
import CoreLocation

/// A place on the Traveller globe.
struct City: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let countryCode: String
    let latitude: Double
    let longitude: Double
    /// Wikipedia article title when it differs from `name`.
    var wikiTitle: String? = nil
    /// A personal trip note ("I was here: …") mirrored from the web concept.
    var trip: String? = nil

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var location: CLLocation { .init(latitude: latitude, longitude: longitude) }
    var country: Country { Country.lookup(countryCode) }
    var articleTitle: String { wikiTitle ?? name }
    var flag: String {
        countryCode.uppercased().unicodeScalars
            .compactMap { UnicodeScalar(127397 + $0.value) }
            .map(String.init).joined()
    }
    var subtitle: String { "\(flag)  \(country.name)" }

    init(_ name: String, _ cc: String, _ lat: Double, _ lon: Double, wiki: String? = nil, trip: String? = nil) {
        self.id = "\(name)-\(cc)".lowercased().replacingOccurrences(of: " ", with: "-")
        self.name = name
        self.countryCode = cc
        self.latitude = lat
        self.longitude = lon
        self.wikiTitle = wiki
        self.trip = trip
    }
}

struct Country {
    let code: String
    let name: String
    let currency: String
    let cuisineArticle: String

    static func lookup(_ code: String) -> Country {
        table[code] ?? Country(code: code, name: code, currency: "USD", cuisineArticle: "Cuisine")
    }

    private static let table: [String: Country] = {
        let rows: [(String, String, String, String)] = [
            ("AE", "United Arab Emirates", "AED", "Emirati cuisine"),
            ("AM", "Armenia", "AMD", "Armenian cuisine"),
            ("GE", "Georgia", "GEL", "Georgian cuisine"),
            ("AZ", "Azerbaijan", "AZN", "Azerbaijani cuisine"),
            ("TR", "Türkiye", "TRY", "Turkish cuisine"),
            ("ME", "Montenegro", "EUR", "Montenegrin cuisine"),
            ("IT", "Italy", "EUR", "Italian cuisine"),
            ("GR", "Greece", "EUR", "Greek cuisine"),
            ("CH", "Switzerland", "CHF", "Swiss cuisine"),
            ("GB", "United Kingdom", "GBP", "British cuisine"),
            ("ID", "Indonesia", "IDR", "Indonesian cuisine"),
            ("US", "United States", "USD", "American cuisine"),
            ("IN", "India", "INR", "Indian cuisine"),
            ("FR", "France", "EUR", "French cuisine"),
            ("DE", "Germany", "EUR", "German cuisine"),
            ("NL", "Netherlands", "EUR", "Dutch cuisine"),
            ("BE", "Belgium", "EUR", "Belgian cuisine"),
            ("ES", "Spain", "EUR", "Spanish cuisine"),
            ("PT", "Portugal", "EUR", "Portuguese cuisine"),
            ("IE", "Ireland", "EUR", "Irish cuisine"),
            ("AT", "Austria", "EUR", "Austrian cuisine"),
            ("CZ", "Czechia", "CZK", "Czech cuisine"),
            ("PL", "Poland", "PLN", "Polish cuisine"),
            ("HU", "Hungary", "HUF", "Hungarian cuisine"),
            ("SE", "Sweden", "SEK", "Swedish cuisine"),
            ("NO", "Norway", "NOK", "Norwegian cuisine"),
            ("DK", "Denmark", "DKK", "Danish cuisine"),
            ("FI", "Finland", "EUR", "Finnish cuisine"),
            ("IS", "Iceland", "ISK", "Icelandic cuisine"),
            ("RO", "Romania", "RON", "Romanian cuisine"),
            ("RS", "Serbia", "RSD", "Serbian cuisine"),
            ("UA", "Ukraine", "UAH", "Ukrainian cuisine"),
            ("LB", "Lebanon", "LBP", "Lebanese cuisine"),
            ("JO", "Jordan", "JOD", "Jordanian cuisine"),
            ("OM", "Oman", "OMR", "Omani cuisine"),
            ("QA", "Qatar", "QAR", "Qatari cuisine"),
            ("EG", "Egypt", "EGP", "Egyptian cuisine"),
            ("MA", "Morocco", "MAD", "Moroccan cuisine"),
            ("NG", "Nigeria", "NGN", "Nigerian cuisine"),
            ("GH", "Ghana", "GHS", "Ghanaian cuisine"),
            ("KE", "Kenya", "KES", "Kenyan cuisine"),
            ("ET", "Ethiopia", "ETB", "Ethiopian cuisine"),
            ("ZA", "South Africa", "ZAR", "South African cuisine"),
            ("PK", "Pakistan", "PKR", "Pakistani cuisine"),
            ("NP", "Nepal", "NPR", "Nepalese cuisine"),
            ("LK", "Sri Lanka", "LKR", "Sri Lankan cuisine"),
            ("BD", "Bangladesh", "BDT", "Bangladeshi cuisine"),
            ("TH", "Thailand", "THB", "Thai cuisine"),
            ("VN", "Vietnam", "VND", "Vietnamese cuisine"),
            ("MY", "Malaysia", "MYR", "Malaysian cuisine"),
            ("SG", "Singapore", "SGD", "Singaporean cuisine"),
            ("PH", "Philippines", "PHP", "Filipino cuisine"),
            ("HK", "Hong Kong", "HKD", "Hong Kong cuisine"),
            ("TW", "Taiwan", "TWD", "Taiwanese cuisine"),
            ("KR", "South Korea", "KRW", "Korean cuisine"),
            ("JP", "Japan", "JPY", "Japanese cuisine"),
            ("AU", "Australia", "AUD", "Australian cuisine"),
            ("NZ", "New Zealand", "NZD", "New Zealand cuisine"),
            ("CA", "Canada", "CAD", "Canadian cuisine"),
            ("MX", "Mexico", "MXN", "Mexican cuisine"),
            ("CU", "Cuba", "CUP", "Cuban cuisine"),
            ("JM", "Jamaica", "JMD", "Jamaican cuisine"),
            ("CO", "Colombia", "COP", "Colombian cuisine"),
            ("PE", "Peru", "PEN", "Peruvian cuisine"),
            ("CL", "Chile", "CLP", "Chilean cuisine"),
            ("AR", "Argentina", "ARS", "Argentine cuisine"),
            ("BR", "Brazil", "BRL", "Brazilian cuisine"),
            ("SA", "Saudi Arabia", "SAR", "Saudi Arabian cuisine"),
            ("KW", "Kuwait", "KWD", "Kuwaiti cuisine"),
            ("BH", "Bahrain", "BHD", "Bahraini cuisine"),
            ("IR", "Iran", "IRR", "Iranian cuisine"),
            ("UZ", "Uzbekistan", "UZS", "Uzbek cuisine"),
            ("KZ", "Kazakhstan", "KZT", "Kazakh cuisine"),
            ("CN", "China", "CNY", "Chinese cuisine"),
            ("TN", "Tunisia", "TND", "Tunisian cuisine"),
            ("TZ", "Tanzania", "TZS", "Tanzanian cuisine"),
        ]
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.0, Country(code: $0.0, name: $0.1, currency: $0.2, cuisineArticle: $0.3)) })
    }()
}
