import Foundation

/// Finds what a product barcode belongs to. Only the number is sent.
enum ProductLookup {
    /// Open Food Facts asks apps to say who they are, and to be named wherever its data is shown.
    static func request(for product: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://world.openfoodfacts.org/api/v2/product/\(product).json?fields=product_name,brands,quantity")!)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2"
        request.setValue("Labelo/\(version) (https://labelo.supersonicbyte.com)", forHTTPHeaderField: "User-Agent")
        return request
    }

    static func page(for product: String) -> URL { URL(string: "https://world.openfoodfacts.org/product/\(product)")! }

    static func words(in data: Data) -> String? {
        struct Answer: Decodable {
            struct Product: Decodable { var product_name: String?, brands: String?, quantity: String? }
            var product: Product?
        }
        let item = try? JSONDecoder().decode(Answer.self, from: data).product
        return [item?.product_name, item?.brands, item?.quantity].compactMap { $0?.nonEmpty }.joined(separator: ", ").nonEmpty
    }
}
