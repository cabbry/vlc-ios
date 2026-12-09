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

NS_ASSUME_NONNULL_BEGIN

extern NSString *const VLCSFTPPrivateKeyStoreErrorDomain;

typedef NS_ENUM(NSInteger, VLCSFTPPrivateKeyStoreErrorCode) {
    VLCSFTPPrivateKeyStoreErrorUnreadableFile = 1,
    VLCSFTPPrivateKeyStoreErrorInvalidKey,
    VLCSFTPPrivateKeyStoreErrorEncryptedKey,
    VLCSFTPPrivateKeyStoreErrorMissingPublicKey,
    VLCSFTPPrivateKeyStoreErrorStorageFailure,
    VLCSFTPPrivateKeyStoreErrorUnsupportedKeyType,
};

/* SSH key pairs imported for SFTP, kept on disk as libvlc reads them there */
@interface VLCSFTPPrivateKeyStore : NSObject

+ (instancetype)sharedStore;

/* publicKeyURL may be nil for an OpenSSH key; \return the name to save */
- (nullable NSString *)importPrivateKeyAtURL:(NSURL *)privateKeyURL
                                publicKeyURL:(nullable NSURL *)publicKeyURL
                                       error:(NSError **)error;

/* \return the path to hand libvlc as sftp-privatekey, nil for no such key */
- (nullable NSString *)pathForKeyNamed:(nullable NSString *)name;

- (void)removeKeyNamed:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
