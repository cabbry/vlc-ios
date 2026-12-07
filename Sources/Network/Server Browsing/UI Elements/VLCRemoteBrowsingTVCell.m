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

NSString *const VLCRemoteBrowsingTVCellIdentifier = @"VLCRemoteBrowsingTVCell";

@interface VLCRemoteBrowsingTVCell ()
@property (nonatomic) IBOutlet NSLayoutConstraint *aspectRationConstraint;
@property (nonatomic) UIImage *symbolImage;

@end

@implementation VLCRemoteBrowsingTVCell

@synthesize thumbnailURL = _thumbnailURL, isDirectory = _isDirectory, couldBeAudioOnlyMedia = _couldBeAudioOnlyMedia;

- (void)awakeFromNib
{
    [super awakeFromNib];
    self.mediaNewLabel.hidden = YES;
    self.checkBoxImageView.hidden = YES;
    _thumbnailImageView.contentMode = UIViewContentModeScaleAspectFit;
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
    [self.thumbnailImageView setImage:self.symbolImage ? [self coloredSymbolImage] : thumbnailImage];
}

- (UIImage *)coloredSymbolImage
{
    UIColor *color = [UIColor.labelColor resolvedColorWithTraitCollection:self.traitCollection];
    UIImage *symbol = [[self.symbolImage imageByApplyingSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:200.]]
                       imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGFloat margin = ceil(symbol.size.height * .1);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(symbol.size.width + 2. * margin, symbol.size.height + 2. * margin)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [symbol drawInRect:CGRectMake(margin, margin, symbol.size.width, symbol.size.height)];
    }];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.symbolImage && [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self.thumbnailImageView setImage:[self coloredSymbolImage]];
    }
}

-(UIImage *)thumbnailImage
{
    return self.thumbnailImageView.image;
}

- (void)setTitle:(NSString *)title
{
    self.titleLabel.text = title;
}

-(void)setMediaProgress:(float)mediaProgress
{
    self.progressView.progress = mediaProgress;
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
