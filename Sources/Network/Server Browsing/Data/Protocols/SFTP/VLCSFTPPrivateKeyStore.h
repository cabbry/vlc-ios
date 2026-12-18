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

NS_ASSUME_NONNULL_BEGIN

extern NSString *const VLCSFTPPrivateKeyStoreErrorDomain;
/* identifies the additional field naming the key of an SFTP login */
extern NSString *const VLCSFTPPrivateKeyFieldIdentifier;

typedef NS_ENUM(NSInteger, VLCSFTPPrivateKeyStoreErrorCode) {
    VLCSFTPPrivateKeyStoreErrorUnreadableFile = 1,
    VLCSFTPPrivateKeyStoreErrorInvalidKey,
    VLCSFTPPrivateKeyStoreErrorOpenSSHKey,
    VLCSFTPPrivateKeyStoreErrorUnsupportedKey,
    VLCSFTPPrivateKeyStoreErrorEncryptedKey,
    VLCSFTPPrivateKeyStoreErrorMissingPublicKey,
    VLCSFTPPrivateKeyStoreErrorStorageFailure,
};

/* SSH keys of the SFTP servers, kept on disk as libvlc reads them there */
@interface VLCSFTPPrivateKeyStore : NSObject

+ (instancetype)sharedStore;

/* \return the name to put in the login's key field, nil on failure */
- (nullable NSString *)importPrivateKeyAtURL:(NSURL *)privateKeyURL
                                publicKeyURL:(nullable NSURL *)publicKeyURL
                                       error:(NSError **)error;

/* names the login's key after its server, or deletes it once the login has none */
- (BOOL)saveKeyOfLogin:(VLCNetworkServerLoginInformation *)login error:(NSError **)error;
- (void)removeKeyOfLogin:(VLCNetworkServerLoginInformation *)login;
/* drops those of \a names which were imported but never saved */
- (void)removeUnsavedKeysNamed:(NSArray<NSString *> *)names;

/* \return the path to hand libvlc as sftp-privatekey, nil without a key */
- (nullable NSString *)pathForKeyOfLogin:(VLCNetworkServerLoginInformation *)login;

@end

NS_ASSUME_NONNULL_END
