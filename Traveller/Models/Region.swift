import Foundation

/// Coarse regions for browsing the globe on a car screen.
enum Region: String, CaseIterable {
    case middleEast = "Middle East & Caucasus"
    case europe = "Europe"
    case africa = "Africa"
    case southAsia = "South Asia"
    case eastAsia = "East & Southeast Asia"
    case oceania = "Oceania & Pacific"
    case northAmerica = "North America"
    case latinAmerica = "Latin America & Caribbean"

    /// Fits under a globe in an image row.
    var shortName: String {
        switch self {
        case .middleEast: "Middle East"
        case .europe: "Europe"
        case .africa: "Africa"
        case .southAsia: "South Asia"
        case .eastAsia: "East Asia"
        case .oceania: "Oceania"
        case .northAmerica: "N. America"
        case .latinAmerica: "Latin America"
        }
    }

    var symbol: String {
        switch self {
        case .europe, .africa, .middleEast: "globe.europe.africa.fill"
        case .southAsia, .eastAsia, .oceania: "globe.asia.australia.fill"
        case .northAmerica, .latinAmerica: "globe.americas.fill"
        }
    }

    static func of(_ city: City) -> Region {
        if city.name == "Honolulu" { return .oceania }
        switch city.countryCode {
        case "AE", "AM", "GE", "AZ", "TR", "LB", "JO", "OM", "QA", "SA", "KW", "BH", "IR", "UZ", "KZ": return .middleEast
        case "EG", "MA", "NG", "GH", "KE", "ET", "ZA", "TN", "TZ": return .africa
        case "IN", "PK", "NP", "LK", "BD": return .southAsia
        case "ID", "TH", "VN", "MY", "SG", "PH", "HK", "TW", "KR", "JP", "CN": return .eastAsia
        case "AU", "NZ": return .oceania
        case "US", "CA": return .northAmerica
        case "MX", "CU", "JM", "CO", "PE", "CL", "AR", "BR": return .latinAmerica
        default: return .europe
        }
    }
}
