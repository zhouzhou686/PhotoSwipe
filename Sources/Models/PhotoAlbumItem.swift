import Foundation
import Photos

/// Represents a user-created album in the iPhone Photos library.
struct PhotoAlbumItem: Identifiable, Hashable {
    let id: String
    let title: String
    let assetCount: Int
    let coverAsset: PHAsset?
    let collection: PHAssetCollection

    init(collection: PHAssetCollection) {
        self.id = collection.localIdentifier
        self.title = collection.localizedTitle ?? "未命名相簿"
        self.collection = collection

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let assets = PHAsset.fetchAssets(in: collection, options: fetchOptions)
        self.assetCount = assets.count
        self.coverAsset = assets.firstObject
    }

    static func == (lhs: PhotoAlbumItem, rhs: PhotoAlbumItem) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
