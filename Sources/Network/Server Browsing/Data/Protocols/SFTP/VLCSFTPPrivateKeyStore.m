/*****************************************************************************
 * VLCSFTPPrivateKeyStore.m
 * VLC for iOS
 *****************************************************************************
 * Copyright (c) 2026 VideoLAN. All rights reserved.
 * $Id$
 *
 * Authors: Jean-Romain Bouquet <cabbry # icloud.com>
 *
 * Refer to the COPYING file of the official project for license.
 *****************************************************************************/

#import "VLCSFTPPrivateKeyStore.h"
#import "VLCNetworkServerLoginInformation.h"

NSString *const VLCSFTPPrivateKeyStoreErrorDomain = @"VLCSFTPPrivateKeyStoreErrorDomain";
NSString *const VLCSFTPPrivateKeyFieldIdentifier = @"VLCNetworkServerSFTPPrivateKey";

static NSString *const VLCSFTPPrivateKeyStoreDirectoryName = @"SSHKeys";
/* a server name never starts with a dot, so an unsaved key cannot clash with one */
static NSString *const VLCSFTPUnsavedKeyPrefix = @".unsaved-";
static NSString *const VLCSFTPPublicKeyExtension = @"pub";

/* a key is a few kB at most, anything larger is not one */
static const NSUInteger VLCSFTPKeyMaximumSize = 64 * 1024;

static NSError *VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorCode code)
{
    NSString *description;
    switch (code) {
        case VLCSFTPPrivateKeyStoreErrorInvalidKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_NOT_A_KEY", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorOpenSSHKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_OPENSSH", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorUnsupportedKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_UNSUPPORTED", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorEncryptedKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_ENCRYPTED", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorMissingPublicKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_NO_PUBLIC_KEY", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorStorageFailure:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_STORAGE_FAILED", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorUnreadableFile:
        default:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_UNREADABLE", nil);
            break;
    }

    return [NSError errorWithDomain:VLCSFTPPrivateKeyStoreErrorDomain
                               code:code
                           userInfo:@{ NSLocalizedDescriptionKey : description }];
}

static VLCNetworkServerLoginInformationField *VLCSFTPPrivateKeyField(VLCNetworkServerLoginInformation *login)
{
    for (VLCNetworkServerLoginInformationField *field in login.additionalFields) {
        if ([field.identifier isEqualToString:VLCSFTPPrivateKeyFieldIdentifier]) {
            return field;
        }
    }
    return nil;
}

@implementation VLCSFTPPrivateKeyStore

+ (instancetype)sharedStore
{
    static VLCSFTPPrivateKeyStore *sharedStore = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedStore = [[VLCSFTPPrivateKeyStore alloc] init];
    });
    return sharedStore;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        /* left by a login used without being saved during an earlier run */
        [self removeUnsavedKeys];
    }
    return self;
}

#pragma mark - API

- (NSString *)importPrivateKeyAtURL:(NSURL *)privateKeyURL publicKeyURL:(NSURL *)publicKeyURL error:(NSError **)error
{
    NSData *privateKey = [self keyDataAtURL:privateKeyURL];
    NSData *publicKey = publicKeyURL ? [self keyDataAtURL:publicKeyURL] : nil;

    VLCSFTPPrivateKeyStoreErrorCode failure;
    if (!privateKey || (publicKeyURL && !publicKey)) {
        failure = VLCSFTPPrivateKeyStoreErrorUnreadableFile;
    } else {
        failure = [self failureForPrivateKey:privateKey publicKey:publicKey];
    }

    NSString *name = [VLCSFTPUnsavedKeyPrefix stringByAppendingString:[NSUUID UUID].UUIDString];
    if (!failure && ![self writePrivateKey:privateKey publicKey:publicKey name:name]) {
        failure = VLCSFTPPrivateKeyStoreErrorStorageFailure;
    }

    if (failure) {
        if (error) {
            *error = VLCSFTPPrivateKeyStoreError(failure);
        }
        return nil;
    }
    return name;
}

- (BOOL)saveKeyOfLogin:(VLCNetworkServerLoginInformation *)login error:(NSError **)error
{
    VLCNetworkServerLoginInformationField *field = VLCSFTPPrivateKeyField(login);
    if (!field) {
        return YES;
    }

    NSString *serverKeyName = [self keyNameForLogin:login];
    NSString *keyName = field.textValue;
    if (keyName.length == 0) {
        [self removeKeyNamed:serverKeyName];
        return YES;
    }
    if ([keyName isEqualToString:serverKeyName]) {
        return YES;
    }

    /* an unsaved key moves in, the key of another server is copied */
    BOOL moves = [keyName hasPrefix:VLCSFTPUnsavedKeyPrefix];
    if (![self copyKeyNamed:keyName toName:serverKeyName removingSource:moves]) {
        if (error) {
            *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorStorageFailure);
        }
        return NO;
    }
    field.textValue = serverKeyName;
    return YES;
}

- (void)removeKeyOfLogin:(VLCNetworkServerLoginInformation *)login
{
    [self removeKeyNamed:VLCSFTPPrivateKeyField(login).textValue];
}

- (void)removeUnsavedKeys
{
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *directory = [self storeDirectory];
    for (NSString *fileName in [fileManager contentsOfDirectoryAtPath:directory error:nil]) {
        if ([fileName hasPrefix:VLCSFTPUnsavedKeyPrefix]) {
            [fileManager removeItemAtPath:[directory stringByAppendingPathComponent:fileName] error:nil];
        }
    }
}

- (NSString *)pathForKeyOfLogin:(VLCNetworkServerLoginInformation *)login
{
    NSString *path = [self pathForKeyNamed:VLCSFTPPrivateKeyField(login).textValue];
    return path && [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}

#pragma mark - key files

- (NSString *)storeDirectory
{
    NSString *libraryDirectory = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [libraryDirectory stringByAppendingPathComponent:VLCSFTPPrivateKeyStoreDirectoryName];
}

/* \return nil for a name which would point out of the store */
- (NSString *)pathForKeyNamed:(NSString *)name
{
    if (name.length == 0 || [name containsString:@"/"]) {
        return nil;
    }
    return [[self storeDirectory] stringByAppendingPathComponent:name];
}

/* plain characters only, as the path ends up in a libvlc option string */
- (NSString *)keyNameForLogin:(VLCNetworkServerLoginInformation *)login
{
    NSMutableString *server = [NSMutableString string];
    if (login.username.length > 0) {
        [server appendFormat:@"%@@", login.username];
    }
    [server appendString:login.address ?: @""];
    if (login.port.integerValue > 0) {
        [server appendFormat:@":%@", login.port];
    }

    NSCharacterSet *otherCharacters = [[NSCharacterSet characterSetWithCharactersInString:
                                        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."] invertedSet];
    NSString *name = [[server componentsSeparatedByCharactersInSet:otherCharacters] componentsJoinedByString:@"_"];
    while ([name hasPrefix:@"."]) {
        name = [name substringFromIndex:1];
    }
    return name.length > 0 ? name : @"server";
}

- (NSData *)keyDataAtURL:(NSURL *)url
{
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (data.length == 0 || data.length > VLCSFTPKeyMaximumSize) {
        return nil;
    }
    return data;
}

/* \return 0 for a pair libvlc can authenticate with */
- (VLCSFTPPrivateKeyStoreErrorCode)failureForPrivateKey:(NSData *)privateKey publicKey:(NSData *)publicKey
{
    NSString *privateKeyText = [[NSString alloc] initWithData:privateKey encoding:NSUTF8StringEncoding];
    if ([privateKeyText containsString:@"-----BEGIN OPENSSH PRIVATE KEY-----"]) {
        return VLCSFTPPrivateKeyStoreErrorOpenSSHKey;
    }
    if (![privateKeyText containsString:@"PRIVATE KEY-----"]) {
        return VLCSFTPPrivateKeyStoreErrorInvalidKey;
    }
    /* the one format the libgcrypt backend of libssh2 reads */
    if (![privateKeyText containsString:@"-----BEGIN RSA PRIVATE KEY-----"]) {
        return VLCSFTPPrivateKeyStoreErrorUnsupportedKey;
    }
    /* libvlc hands no passphrase to libssh2 */
    if ([privateKeyText containsString:@"Proc-Type: 4,ENCRYPTED"]) {
        return VLCSFTPPrivateKeyStoreErrorEncryptedKey;
    }

    NSString *publicKeyText = publicKey ? [[NSString alloc] initWithData:publicKey encoding:NSUTF8StringEncoding] : nil;
    if (![publicKeyText hasPrefix:@"ssh-rsa "]) {
        return VLCSFTPPrivateKeyStoreErrorMissingPublicKey;
    }
    return 0;
}

- (BOOL)writePrivateKey:(NSData *)privateKey publicKey:(NSData *)publicKey name:(NSString *)name
{
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *directory = [self storeDirectory];
    NSDictionary *directoryAttributes = @{ NSFilePosixPermissions : @(0700),
                                           NSFileProtectionKey : NSFileProtectionCompleteUntilFirstUserAuthentication };
    if (![fileManager fileExistsAtPath:directory]
        && ![fileManager createDirectoryAtPath:directory
                   withIntermediateDirectories:YES
                                    attributes:directoryAttributes
                                         error:nil]) {
        return NO;
    }

    NSString *path = [self pathForKeyNamed:name];
    NSDictionary *fileAttributes = @{ NSFilePosixPermissions : @(0600),
                                      NSFileProtectionKey : NSFileProtectionCompleteUntilFirstUserAuthentication };
    if (!path
        || ![fileManager createFileAtPath:path contents:privateKey attributes:fileAttributes]
        || ![fileManager createFileAtPath:[path stringByAppendingPathExtension:VLCSFTPPublicKeyExtension]
                                 contents:publicKey
                               attributes:fileAttributes]) {
        [self removeKeyNamed:name];
        return NO;
    }
    return YES;
}

/* replaces whatever key \a destination held */
- (BOOL)copyKeyNamed:(NSString *)source toName:(NSString *)destination removingSource:(BOOL)removingSource
{
    NSString *sourcePath = [self pathForKeyNamed:source];
    NSData *privateKey = sourcePath ? [NSData dataWithContentsOfFile:sourcePath] : nil;
    NSData *publicKey = sourcePath ? [NSData dataWithContentsOfFile:[sourcePath stringByAppendingPathExtension:VLCSFTPPublicKeyExtension]] : nil;
    if (!privateKey || !publicKey) {
        return NO;
    }

    [self removeKeyNamed:destination];
    if (![self writePrivateKey:privateKey publicKey:publicKey name:destination]) {
        return NO;
    }
    if (removingSource) {
        [self removeKeyNamed:source];
    }
    return YES;
}

- (void)removeKeyNamed:(NSString *)name
{
    NSString *path = [self pathForKeyNamed:name];
    if (!path) {
        return;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    [fileManager removeItemAtPath:path error:nil];
    [fileManager removeItemAtPath:[path stringByAppendingPathExtension:VLCSFTPPublicKeyExtension] error:nil];
}

@end
