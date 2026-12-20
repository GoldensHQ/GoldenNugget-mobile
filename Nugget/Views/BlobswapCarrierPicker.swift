import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Presents the blobswap carrier folder picker and continues the apply once
    /// a folder is stored.
    ///
    /// A Hotd0g apply cannot start without a carrier: blobswap forges its
    /// FileProvider bookmark from one, so an apply without it would silently
    /// fall back to hotd0g's own bookmark or fail halfway. The picker is
    /// attached to the apply control itself, because several pages already host
    /// other document pickers and stacked `fileImporter` modifiers shadow each
    /// other on iOS 26.
    func blobswapCarrierPicker(isPresented: Binding<Bool>,
                               onError: @escaping (String) -> Void,
                               onReady: @escaping () -> Void) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do {
                    try BlobswapCarrier.set(url: url)
                    onReady()
                } catch {
                    onError(error.localizedDescription)
                }
            case .failure(let error):
                onError(error.localizedDescription)
            }
        }
    }
}
