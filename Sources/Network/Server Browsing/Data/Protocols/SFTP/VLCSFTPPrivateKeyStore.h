/*****************************************************************************
 * VLCSFTPPrivateKeyStore.h
 * VLC for iOS
 *****************************************************************************
 * Copyright (c) 2026 VideoLAN. All rights reserved.
 * $Id$
 *
 * Authors: Jean-Romain Bouquet <cabbry # icloud.com>
 *
 * Refer to the COPYING file of the official project for license.
 *****************************************************************************/

#import <Foundation/Foundation.h>

@class VLCNetworkServerLoginInformation;
@class VLCNetworkServerLoginInformationField;

NS_ASSUME_NONNULL_BEGIN

@interface VLCSFTPPrivateKeyStore : NSObject

+ (NSArray<VLCNetworkServerLoginInformationField *> *)loginFields;

+ (BOOL)importKeysAtURLs:(NSArray<NSURL *> *)urls
               intoLogin:(VLCNetworkServerLoginInformation *)login
                   error:(NSError **)error;
+ (nullable NSString *)failureForKeyPairOfLogin:(VLCNetworkServerLoginInformation *)login;

+ (nullable NSString *)temporaryPathForKeyOfLogin:(VLCNetworkServerLoginInformation *)login;
+ (void)removeTemporaryKeys;

@end

NS_ASSUME_NONNULL_END
