/*****************************************************************************
 * VLC for iOS
 *****************************************************************************
 * Copyright (c) 2015 VideoLAN. All rights reserved.
 * $Id$
 *
 * Authors: Tobias Conradi <videolan # tobias-conradi.de>
 *
 * Refer to the COPYING file of the official project for license.
 *****************************************************************************/

#import "VLCServerBrowsingTVViewController.h"
#import "VLC-Swift.h"
#import "VLCRemoteBrowsingTVCell.h"
#import "VLCPlayerDisplayController.h"
#import "VLCPlaybackService.h"
#import "VLCServerBrowsingController.h"
#import "VLCNetworkServerSearchBrowser.h"
#import "VLCMaskView.h"
#import "GRKArrayDiff+UICollectionView.h"
#import "VLCFavoriteService.h"
#import "VLCAppCoordinator.h"

@interface VLCServerBrowsingTVViewController () <MediaLibraryObserver>
{
    UIActivityIndicatorView *_activityIndicator;
    VLCFavoriteService *_favoriteService;
}
@property (nonatomic) VLCServerBrowsingController *browsingController;
@property (nonatomic) NSArray<id <VLCNetworkServerBrowserItem>> *items;
@property (nonatomic) UITapGestureRecognizer *cancelRecognizer;
@end

@implementation VLCServerBrowsingTVViewController
@synthesize subdirectoryBrowserClass = _subdirectoryBrowserClass;

- (instancetype)initWithServerBrowser:(id<VLCNetworkServerBrowser>)serverBrowser
{
    self = [super initWithNibName:@"VLCRemoteBrowsingCollectionViewController" bundle:nil];
    if (self) {
        _serverBrowser = serverBrowser;
        serverBrowser.delegate = self;

        _browsingController = [[VLCServerBrowsingController alloc] initWithViewController:self serverBrowser:serverBrowser];
        _favoriteService = [[VLCAppCoordinator sharedInstance] favoriteService];
        [[VLCAppCoordinator sharedInstance].mediaLibraryService addObserver:self];
        
        self.title = serverBrowser.title;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.browsingController.cellSize = ((UICollectionViewFlowLayout *)self.collectionViewLayout).itemSize;

    self.nothingFoundLabel.text = NSLocalizedString(@"EMPTY_FOLDER", nil);
    [self.nothingFoundLabel sizeToFit];
    self.nothingFoundLabel.hidden = YES;
    UIView *nothingFoundView = self.nothingFoundView;
    [nothingFoundView sizeToFit];
    [nothingFoundView setTranslatesAutoresizingMaskIntoConstraints:NO];
    [self.view addSubview:nothingFoundView];

    NSLayoutConstraint *yConstraint = [NSLayoutConstraint constraintWithItem:nothingFoundView
                                                                   attribute:NSLayoutAttributeCenterY
                                                                   relatedBy:NSLayoutRelationEqual
                                                                      toItem:self.view
                                                                   attribute:NSLayoutAttributeCenterY
                                                                  multiplier:1.0
                                                                    constant:0.0];
    [self.view addConstraint:yConstraint];
    NSLayoutConstraint *xConstraint = [NSLayoutConstraint constraintWithItem:nothingFoundView
                                                                   attribute:NSLayoutAttributeCenterX
                                                                   relatedBy:NSLayoutRelationEqual
                                                                      toItem:self.view
                                                                   attribute:NSLayoutAttributeCenterX
                                                                  multiplier:1.0
                                                                    constant:0.0];
    [self.view addConstraint:xConstraint];

    _activityIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _activityIndicator.center = self.view.center;
    _activityIndicator.color = PresentationTheme.current.colors.orangeUI;
    _activityIndicator.color = [UIColor orangeColor];
    _activityIndicator.autoresizingMask = UIViewAutoresizingFlexibleBottomMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;
    _activityIndicator.hidesWhenStopped = YES;
    [_activityIndicator startAnimating];
    [self.view addSubview:_activityIndicator];
    
    UILongPressGestureRecognizer *recognizer = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(startFavMode:)];
    recognizer.allowedPressTypes = @[@(UIPressTypeSelect)];
    recognizer.minimumPressDuration = 1.0;
    [self.view addGestureRecognizer:recognizer];

    UITapGestureRecognizer *cancelRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(endFavMode)];
    cancelRecognizer.allowedPressTypes = @[@(UIPressTypeSelect),@(UIPressTypeMenu)];
    cancelRecognizer.enabled = self.editing;
    self.cancelRecognizer = cancelRecognizer;
    [self.view addGestureRecognizer:cancelRecognizer];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self.serverBrowser update];
    [self configureVisibleCellsWithURL:nil];
}

- (void)configureCell:(UICollectionViewCell *)cell withItem:(id<VLCNetworkServerBrowserItem>)item
{
    if ([cell conformsToProtocol:@protocol(VLCRemoteBrowsingCell)]) {
        [self.browsingController configureCell:(id<VLCRemoteBrowsingCell>)cell withItem:item];
    }

    // on tvOS, isFavorable shows the heart of favorited items, unlike the iOS meaning set above
    if ([cell isKindOfClass:[VLCRemoteBrowsingTVCell class]]) {
        ((VLCRemoteBrowsingTVCell *)cell).isFavorable = [_favoriteService isFavoriteURL:item.URL];
    }
}

// a nil URL configures all the visible cells
- (void)configureVisibleCellsWithURL:(nullable NSURL *)url
{
    NSString *decodedURL = url.absoluteString.stringByRemovingPercentEncoding;
    for (NSIndexPath *indexPath in self.collectionView.indexPathsForVisibleItems) {
        if (indexPath.row >= self.items.count) {
            continue;
        }
        id<VLCNetworkServerBrowserItem> item = self.items[indexPath.row];
        if (url && ![item.URL.absoluteString.stringByRemovingPercentEncoding isEqualToString:decodedURL]) {
            continue;
        }
        [self configureCell:[self.collectionView cellForItemAtIndexPath:indexPath] withItem:item];
    }
}

#pragma mark - MediaLibraryObserver

- (void)medialibrary:(MediaLibraryService *)medialibrary
      thumbnailReady:(VLCMLMedia *)media
                type:(VLCMLThumbnailSizeType)type
             success:(BOOL)success
{
    if (!success || type != VLCMLThumbnailSizeTypeThumbnail) {
        return;
    }
    NSURL *url = media.mainFile.mrl;
    if (!url) {
        return;
    }
    // the library generates the thumbnail of a media during its first playback, often after it ends
    dispatch_async(dispatch_get_main_queue(), ^{
        [self configureVisibleCellsWithURL:url];
    });
}

- (void)setSubdirectoryBrowserClass:(Class)subdirectoryBrowserClass
{
    NSParameterAssert([subdirectoryBrowserClass isSubclassOfClass:[VLCServerBrowsingTVViewController class]]);
    _subdirectoryBrowserClass = subdirectoryBrowserClass;
}

- (Class)subdirectoryBrowserClass
{
    return _subdirectoryBrowserClass ?: [self class];
}

#pragma mark - Trigger Favorite Mode
- (void)startFavMode:(UILongPressGestureRecognizer *)recognizer
{
    // a long press calls its action again when it changes and ends
    if (recognizer.state != UIGestureRecognizerStateBegan) {
        return;
    }

    NSIndexPath *indexPath = [self focusedIndexPath];
    if (!indexPath || indexPath.row >= self.items.count) {
        return;
    }

    id<VLCNetworkServerBrowserItem> item = self.items[indexPath.row];
    if (!item.isContainer) {
        return;
    }

    VLCFavorite *favorite = [[VLCFavorite alloc] init];
    favorite.url = item.URL;
    
    UIAlertController *alertController;
    UIAlertAction *alertAction;
    
    if (![_favoriteService isFavoriteURL:favorite.url]) {
         favorite.userVisibleName = item.name;
         NSString *titleString = NSLocalizedString(@"FAVORITE_ALERT_TITLE", nil);
         NSString *buttonString = NSLocalizedString(@"ADD_FAVORITE", nil);
         alertController = [UIAlertController alertControllerWithTitle: titleString message:nil preferredStyle:UIAlertControllerStyleAlert];
         alertAction = [UIAlertAction actionWithTitle: buttonString style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
             [self setMediaFav:favorite isFavorite:YES];
        }];
     }
     else {
          NSString *titleString = NSLocalizedString(@"UNFAVORITE_ALERT_TITLE", nil);
          NSString *buttonString = NSLocalizedString(@"REMOVE_FAVORITE", nil);
          alertController = [UIAlertController alertControllerWithTitle: titleString message:nil preferredStyle:UIAlertControllerStyleAlert];
          alertAction = [UIAlertAction actionWithTitle: buttonString style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
              [self setMediaFav:favorite isFavorite:NO];
         }];
     }
    
    NSString *cancelTitle = NSLocalizedString(@"BUTTON_CANCEL", nil);
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle: cancelTitle style:UIAlertActionStyleDestructive handler:nil] ;
    [alertController addAction:alertAction];
    [alertController addAction:cancelAction];
    [self presentViewController:alertController animated:YES completion:nil];
}

- (NSIndexPath *)focusedIndexPath
{
    for (UICollectionViewCell *cell in self.collectionView.visibleCells) {
        if (cell.focused) {
            return [self.collectionView indexPathForCell:cell];
        }
    }
    return nil;
}

- (void)endFavMode
{
    self.editing = NO;
}

- (void)setMediaFav:(VLCFavorite *)favorite isFavorite:(BOOL)isFavorite {
    if (isFavorite) {
        [_favoriteService addFavorite:favorite];
    } else {
        [_favoriteService removeFavorite:favorite];
    }
    [self.collectionView reloadData];
}
#pragma mark -

- (void)reloadData
{
    // the presented search shows its own results
    if (!self.presentedViewController) {
        [_activityIndicator startAnimating];
    }
    [self.serverBrowser update];
}

- (void)applicationDidBecomeActive:(NSNotification *)notification
{
    // search results get reloaded through the browser they filter
    if (self.viewIfLoaded.window == nil || [self.serverBrowser isKindOfClass:[VLCNetworkServerSearchBrowser class]]) {
        return;
    }
    _reloadingAutomatically = YES;
    [self reloadData];
}

#pragma mark - VLCNetworkServerBrowserDelegate

- (void)networkServerBrowserDidUpdate:(id<VLCNetworkServerBrowser>)networkBrowser
{
    self.title = networkBrowser.title;

    NSArray *oldItems = self.items;
    NSArray *newItems = networkBrowser.items;
    GRKArrayDiff *diff = [[GRKArrayDiff alloc] initWithPreviousArray:oldItems
                                                        currentArray:newItems
                                                       identityBlock:^NSString * _Nullable(id <VLCNetworkServerBrowserItem> item) {
        return [NSString stringWithFormat:@"%@#%@",item.URL.absoluteString ?: @"", item.name];
    }
                                                       modifiedBlock:nil];

    [diff performBatchUpdatesWithCollectionView:self.collectionView
                                        section:0
                               dataSourceUpdate:^{
        self.items = newItems;
    } completion:nil];
    _reloadingAutomatically = NO;
    [self->_activityIndicator stopAnimating];
    if (self.items.count == 0) {
        self.nothingFoundLabel.hidden = NO;
    }
}

- (void)networkServerBrowserEndParsing:(id<VLCNetworkServerBrowser>)networkBrowser
{
    [self networkServerBrowserDidUpdate:networkBrowser];
}

- (void)networkServerBrowser:(id<VLCNetworkServerBrowser>)networkBrowser requestDidFailWithError:(NSError *)error {

    // keep the listing shown without an alert when reloading on return to the app
    if (!_reloadingAutomatically) {
        [self vlc_showAlertWithTitle:NSLocalizedString(@"LOCAL_SERVER_CONNECTION_FAILED_TITLE", nil)
                             message:NSLocalizedString(@"LOCAL_SERVER_CONNECTION_FAILED_MESSAGE", nil)
                         buttonTitle:NSLocalizedString(@"BUTTON_OK", nil)];
    }
    _reloadingAutomatically = NO;

    [_activityIndicator stopAnimating];
}

#pragma mark -

- (void)didSelectItem:(id<VLCNetworkServerBrowserItem>)item index:(NSUInteger)index singlePlayback:(BOOL)singlePlayback
{
    if (item.isContainer) {
        VLCServerBrowsingTVViewController *targetViewController = [[self.subdirectoryBrowserClass alloc] initWithServerBrowser:item.containerBrowser];
        [self showViewController:targetViewController sender:self];
    } else {
        if (singlePlayback) {
            [self.browsingController streamFileForItem:item];
        } else {
            VLCMediaList *mediaList = self.serverBrowser.mediaList;
            [self.browsingController configureSubtitlesInMediaList:mediaList];
            [self.browsingController streamMediaList:mediaList startingAtIndex:index];
        }
    }
}


#pragma mark - collection view data source

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section
{
    NSInteger count = self.items.count;
    self.nothingFoundView.hidden = count > 0;
    return count;
}

- (void)collectionView:(UICollectionView *)collectionView willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)indexPath
{
    NSArray *items = self.items;
    NSInteger row = indexPath.row;
    if (row < items.count) {
        [self configureCell:cell withItem:items[row]];
    }

    if (row == collectionView.indexPathsForVisibleItems.lastObject.row) {
        [_activityIndicator stopAnimating];
	}
   
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath
{
    NSInteger row = indexPath.row;
    id<VLCNetworkServerBrowserItem> item = self.items[row];

    // would make sence if item came from search which isn't
    // currently the case on the TV
    const BOOL singlePlayback = ![[NSUserDefaults standardUserDefaults] boolForKey:kVLCAutomaticallyPlayNextItem];
    [self didSelectItem:item index:row singlePlayback:singlePlayback];
}

@end
