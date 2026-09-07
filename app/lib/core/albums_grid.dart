/// Albums grid: user albums first, Recently deleted always last.
bool isRecentlyDeletedAlbumIndex(int index, int userAlbumCount) =>
    index == userAlbumCount;

int albumsGridTileCount(int userAlbumCount) => userAlbumCount + 1;
