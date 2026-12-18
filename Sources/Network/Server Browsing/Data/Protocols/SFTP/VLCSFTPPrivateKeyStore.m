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

#import <CommonCrypto/CommonDigest.h>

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
        [self excludeStoreFromBackup];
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
    /* fork only: a key saved before key names carried a hash moves to its new name */
    moves = moves || (serverKeyName.length == keyName.length + 9 && [serverKeyName hasPrefix:[keyName stringByAppendingString:@"-"]]);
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

- (void)removeUnsavedKeysNamed:(NSArray<NSString *> *)names
{
    for (NSString *name in names) {
        if ([name hasPrefix:VLCSFTPUnsavedKeyPrefix]) {
            [self removeKeyNamed:name];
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

/* a backup would carry the keys in clear, without the keychain items naming them */
- (void)excludeStoreFromBackup
{
    NSURL *directoryURL = [NSURL fileURLWithPath:[self storeDirectory] isDirectory:YES];
    [directoryURL setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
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

    /* the hash keeps apart the servers the readable part mixes up, as "a@b" and "a_b" */
    const char *serverBytes = server.UTF8String;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(serverBytes, (CC_LONG)strlen(serverBytes), digest);
    return [NSString stringWithFormat:@"%@-%02x%02x%02x%02x",
            name.length > 0 ? name : @"server", digest[0], digest[1], digest[2], digest[3]];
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
    if (!privateKeyText) {
        return VLCSFTPPrivateKeyStoreErrorInvalidKey;
    }
    /* fork only: the TestFlight VLCKit carries the libssh2 patch of vlc!11043 */
    NSRange openSSHHeader = [privateKeyText rangeOfString:@"-----BEGIN OPENSSH PRIVATE KEY-----"];
    if (openSSHHeader.location != NSNotFound) {
        NSString *body = [privateKeyText substringFromIndex:NSMaxRange(openSSHHeader)];
        body = [body componentsSeparatedByString:@"-----END"].firstObject;
        NSData *container = [[NSData alloc] initWithBase64EncodedString:body
                                                                options:NSDataBase64DecodingIgnoreUnknownCharacters];
        /* "openssh-key-v1\0" then the cipher name, "none" when unencrypted */
        static const char unencrypted[] = "openssh-key-v1\0\0\0\0\4none";
        NSData *expected = [NSData dataWithBytes:unencrypted length:sizeof(unencrypted) - 1];
        if (container.length < expected.length
            || ![[container subdataWithRange:NSMakeRange(0, expected.length)] isEqualToData:expected]) {
            return VLCSFTPPrivateKeyStoreErrorEncryptedKey;
        }
    } else {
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
    [self excludeStoreFromBackup];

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

/* replaces whatever key \a destination held, which stays in place on failure */
- (BOOL)copyKeyNamed:(NSString *)source toName:(NSString *)destination removingSource:(BOOL)removingSource
{
    NSString *replacement = source;
    if (!removingSource) {
        NSString *sourcePath = [self pathForKeyNamed:source];
        NSData *privateKey = sourcePath ? [NSData dataWithContentsOfFile:sourcePath] : nil;
        NSData *publicKey = sourcePath ? [NSData dataWithContentsOfFile:[sourcePath stringByAppendingPathExtension:VLCSFTPPublicKeyExtension]] : nil;
        replacement = [VLCSFTPUnsavedKeyPrefix stringByAppendingString:[NSUUID UUID].UUIDString];
        if (!privateKey || !publicKey
            || ![self writePrivateKey:privateKey publicKey:publicKey name:replacement]) {
            return NO;
        }
    }

    if (![self moveKeyNamed:replacement overKeyNamed:destination]) {
        if (!removingSource) {
            [self removeKeyNamed:replacement];
        }
        return NO;
    }
    return YES;
}

/* the previous pair of \a destination is set aside, and put back on failure */
- (BOOL)moveKeyNamed:(NSString *)source overKeyNamed:(NSString *)destination
{
    NSString *destinationPath = [self pathForKeyNamed:destination];
    BOOL hadDestination = destinationPath && [[NSFileManager defaultManager] fileExistsAtPath:destinationPath];
    NSString *backup = [VLCSFTPUnsavedKeyPrefix stringByAppendingString:[NSUUID UUID].UUIDString];
    if (hadDestination && ![self renameKeyNamed:destination toName:backup]) {
        return NO;
    }

    if (![self renameKeyNamed:source toName:destination]) {
        if (hadDestination) {
            [self renameKeyNamed:backup toName:destination];
        }
        return NO;
    }
    [self removeKeyNamed:backup];
    return YES;
}

/* moves both files of a pair, or neither */
- (BOOL)renameKeyNamed:(NSString *)source toName:(NSString *)name
{
    NSString *sourcePath = [self pathForKeyNamed:source];
    NSString *path = [self pathForKeyNamed:name];
    if (!sourcePath || !path) {
        return NO;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    [self removeKeyNamed:name];
    if (![fileManager moveItemAtPath:sourcePath toPath:path error:nil]) {
        return NO;
    }
    if (![fileManager moveItemAtPath:[sourcePath stringByAppendingPathExtension:VLCSFTPPublicKeyExtension]
                              toPath:[path stringByAppendingPathExtension:VLCSFTPPublicKeyExtension]
                               error:nil]) {
        [fileManager moveItemAtPath:path toPath:sourcePath error:nil];
        return NO;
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
