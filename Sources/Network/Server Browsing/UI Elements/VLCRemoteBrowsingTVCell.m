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
    IBOutlet UIView *_progressFillView;
    IBOutlet NSLayoutConstraint *_progressFillWidthConstraint;
}
@property (nonatomic) IBOutlet NSLayoutConstraint *aspectRationConstraint;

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
    _progressFillView.backgroundColor = PresentationTheme.current.colors.orangeUI;
    _favorite.hidden = YES;
    self.selectedPreviously = NO;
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

-(void)setMediaProgress:(float)mediaProgress
{
    _progressFillWidthConstraint.active = NO;
    _progressFillWidthConstraint = [_progressFillView.widthAnchor constraintEqualToAnchor:self.progressView.widthAnchor
                                                                         multiplier:MAX(mediaProgress, .001)];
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
