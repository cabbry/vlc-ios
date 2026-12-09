/*****************************************************************************
 * VLC for iOS
 *****************************************************************************
 * Copyright (c) 2015, 2020 VideoLAN. All rights reserved.
 * $Id$
 *
 * Authors: Tobias Conradi <videolan # tobias-conradi.de>
 *          Felix Paul Kühne <fkuehne # videolan.org>
 *
 * Refer to the COPYING file of the official project for license.
 *****************************************************************************/

#import "VLCRemoteBrowsingTVCell.h"
#import "VLC-Swift.h"
#import "UIImage+PaddedImage.h"

NSString *const VLCRemoteBrowsingTVCellIdentifier = @"VLCRemoteBrowsingTVCell";
// side of the thumbnail image view in VLCRemoteBrowsingTVCell.xib
static const CGFloat kVLCRemoteBrowsingTVCellThumbnailSide = 180.;

@interface VLCRemoteBrowsingTVCell ()
@property (nonatomic) IBOutlet NSLayoutConstraint *aspectRationConstraint;
@property (nonatomic) UIView *progressTrackView;
@property (nonatomic) UIView *progressFillView;
@property (nonatomic) UIImage *symbolImage;

@end

@implementation VLCRemoteBrowsingTVCell

@synthesize thumbnailURL = _thumbnailURL, isDirectory = _isDirectory, couldBeAudioOnlyMedia = _couldBeAudioOnlyMedia;

+ (UIImage *)thumbnailImageForSymbol:(NSString *)symbol
{
    return [UIImage paddedImageForSymbol:symbol ofSize:CGSizeMake(kVLCRemoteBrowsingTVCellThumbnailSide, kVLCRemoteBrowsingTVCellThumbnailSide)];
}

- (void)awakeFromNib
{
    [super awakeFromNib];
    self.mediaNewLabel.hidden = YES;
    self.checkBoxImageView.hidden = YES;
    _thumbnailImageView.contentMode = UIViewContentModeScaleAspectFit;
    _progressView.progressTintColor = UIColor.clearColor;
    _progressView.trackTintColor = UIColor.clearColor;
    _progressTrackView = [[UIView alloc] init];
    _progressTrackView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
        return [UIColor colorWithWhite:traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? .35 : .8 alpha:1.];
    }];
    [_progressView addSubview:_progressTrackView];
    _progressFillView = [[UIView alloc] init];
    _progressFillView.backgroundColor = UIColor.systemOrangeColor;
    [_progressView addSubview:_progressFillView];
    _favorite.hidden = YES;
    self.selectedPreviously = NO;
    [self prepareForReuse];
}

- (void)prepareForReuse
{
    [super prepareForReuse];
    [self.thumbnailImageView cancelLoading];
    self.symbolImage = nil;
    self.title = nil;
    self.subtitle = nil;
    self.selectedPreviously = NO;
    self.progressView.hidden = YES;
}

- (void)setIsFavorable:(BOOL)isFavorable
{
    _favorite.hidden = !isFavorable;
}

- (void)setThumbnailURL:(NSURL *)thumbnailURL
{
    _thumbnailURL = thumbnailURL;
    if (_thumbnailURL) {
        self.symbolImage = nil;
        [self.thumbnailImageView setImageWithURL:thumbnailURL];
    }
}

- (void)setThumbnailImage:(UIImage *)thumbnailImage
{
    self.symbolImage = thumbnailImage.isSymbolImage ? thumbnailImage : nil;
    [self.thumbnailImageView setImage:self.symbolImage ? [self renderedSymbolImage] : thumbnailImage];
}

- (UIImage *)renderedSymbolImage
{
    static NSCache<UIImage *, UIImage *> *darkCache, *lightCache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        darkCache = [[NSCache alloc] init];
        lightCache = [[NSCache alloc] init];
    });
    NSCache<UIImage *, UIImage *> *cache = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? darkCache : lightCache;
    UIImage *rendered = [cache objectForKey:self.symbolImage];
    if (rendered) {
        return rendered;
    }

    UIImage *image = [self.symbolImage imageByApplyingSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:200.]];
    CGFloat margin = ceil(image.size.height * .1);
    UIColor *color = [UIColor.labelColor resolvedColorWithTraitCollection:self.traitCollection];
    image = [image imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(image.size.width + 2. * margin, image.size.height + 2. * margin)];
    rendered = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake(margin, margin, image.size.width, image.size.height)];
    }];
    [cache setObject:rendered forKey:self.symbolImage];
    return rendered;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.symbolImage && [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self.thumbnailImageView setImage:[self renderedSymbolImage]];
    }
}

-(UIImage *)thumbnailImage
{
    return self.symbolImage ?: self.thumbnailImageView.image;
}

- (void)setTitle:(NSString *)title
{
    self.titleLabel.text = title;
}

-(void)setMediaProgress:(float)mediaProgress
{
    self.progressView.progress = mediaProgress;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGRect bounds = self.progressView.bounds;
    self.progressTrackView.frame = bounds;
    CGFloat width = bounds.size.width * self.progressView.progress;
    BOOL rightToLeft = self.progressView.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.progressFillView.frame = CGRectMake(rightToLeft ? bounds.size.width - width : 0., 0., width, bounds.size.height);
}

-(void)setMediaIsNew:(BOOL)mediaIsNew
{
    self.mediaNewLabel.hidden = mediaIsNew;
}

-(void)setCheckBoxImageView
{
    self.checkBoxImageView.image =  self.selectedPreviously ? [UIImage imageNamed:@"checkboxEmpty"] : [UIImage imageNamed:@"checkboxSelected"];
    self.selectedPreviously = !_selectedPreviously;
}

-(void)setProgressViewHidden:(BOOL)progressViewHidden
{
    self.progressView.hidden = progressViewHidden;
}

- (NSString *)title
{
    return self.titleLabel.text;
}

- (void)setSubtitle:(NSString *)subtitle
{
    self.subtitleLabel.text = subtitle;
}

- (NSString *)subtitle
{
    return self.subtitleLabel.text;
}

- (void)didUpdateFocusInContext:(UIFocusUpdateContext *)context withAnimationCoordinator:(UIFocusAnimationCoordinator *)coordinator
{
    [coordinator addCoordinatedAnimations:^{
        CGAffineTransform transform = context.nextFocusedView != self ? CGAffineTransformIdentity : CGAffineTransformMakeScale(1.05, 1.05);
        self.titleLabel.transform = transform;
        self.subtitleLabel.transform = transform;
        self.favorite.transform = transform;
    } completion:nil];
}

@synthesize isFavorable;
@synthesize mediaProgress;

@synthesize mediaIsNew;

@synthesize progressViewHidden;

@end
