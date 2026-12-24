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
{
    UIView *_progressTrackView;
    UIView *_progressFillView;
    NSLayoutConstraint *_progressFillWidthConstraint;
    float _mediaProgress;
}
@property (nonatomic) IBOutlet NSLayoutConstraint *aspectRationConstraint;

@end

static const CGFloat kVLCRemoteBrowsingTVCellProgressInset = 12.;
static const CGFloat kVLCRemoteBrowsingTVCellProgressHeight = 6.;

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
    _favorite.hidden = YES;
    self.selectedPreviously = NO;

    // in the overlay of the thumbnail, so that the bar follows the focus effect
    _progressTrackView = [[UIView alloc] init];
    _progressTrackView.translatesAutoresizingMaskIntoConstraints = NO;
    _progressTrackView.backgroundColor = PresentationTheme.currentExcludingWhite.colors.overlayHairlineColor;
    _progressTrackView.layer.cornerRadius = kVLCRemoteBrowsingTVCellProgressHeight / 2.;
    _progressTrackView.clipsToBounds = YES;
    _progressTrackView.hidden = YES;
    _progressFillView = [[UIView alloc] init];
    _progressFillView.translatesAutoresizingMaskIntoConstraints = NO;
    _progressFillView.backgroundColor = PresentationTheme.current.colors.orangeUI;
    [_progressTrackView addSubview:_progressFillView];
    UIView *overlayView = _thumbnailImageView.overlayContentView;
    [overlayView addSubview:_progressTrackView];
    [NSLayoutConstraint activateConstraints:@[
        [_progressTrackView.leadingAnchor constraintEqualToAnchor:overlayView.leadingAnchor constant:kVLCRemoteBrowsingTVCellProgressInset],
        [_progressTrackView.trailingAnchor constraintEqualToAnchor:overlayView.trailingAnchor constant:-kVLCRemoteBrowsingTVCellProgressInset],
        [_progressTrackView.bottomAnchor constraintEqualToAnchor:overlayView.bottomAnchor constant:-kVLCRemoteBrowsingTVCellProgressInset],
        [_progressTrackView.heightAnchor constraintEqualToConstant:kVLCRemoteBrowsingTVCellProgressHeight],
        [_progressFillView.leadingAnchor constraintEqualToAnchor:_progressTrackView.leadingAnchor],
        [_progressFillView.topAnchor constraintEqualToAnchor:_progressTrackView.topAnchor],
        [_progressFillView.bottomAnchor constraintEqualToAnchor:_progressTrackView.bottomAnchor],
    ]];
    [self setMediaProgress:0.];

    [self prepareForReuse];
}

- (void)prepareForReuse
{
    [super prepareForReuse];
    [self.thumbnailImageView cancelLoading];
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
        [self.thumbnailImageView setImageWithURL:thumbnailURL];
    }
}

- (void)setThumbnailImage:(UIImage *)thumbnailImage
{
    [self.thumbnailImageView setImage:thumbnailImage];
}

-(UIImage *)thumbnailImage
{
    return self.thumbnailImageView.image;
}

- (void)setTitle:(NSString *)title
{
    self.titleLabel.text = title;
}

-(void)setMediaProgress:(float)progress
{
    _mediaProgress = progress;
    _progressFillWidthConstraint.active = NO;
    _progressFillWidthConstraint = [_progressFillView.widthAnchor constraintEqualToAnchor:_progressTrackView.widthAnchor
                                                                       multiplier:MIN(MAX(progress, 0.f), 1.f)];
    _progressFillWidthConstraint.active = YES;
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
    _progressTrackView.hidden = progressViewHidden;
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
@synthesize mediaProgress = _mediaProgress;

@synthesize mediaIsNew;

@synthesize progressViewHidden;

@end
