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

static NSString *const VLCSFTPPrivateKeyFieldIdentifier = @"VLCSFTPPrivateKey";
static NSString *const VLCSFTPPublicKeyFieldIdentifier = @"VLCSFTPPublicKey";
static NSString *const VLCSFTPTemporaryKeysDirectoryName = @"SSHKeys";
static const unsigned long long VLCSFTPKeyMaximumSize = 64 * 1024;

@implementation VLCSFTPPrivateKeyStore

#pragma mark - login fields

+ (NSArray<VLCNetworkServerLoginInformationField *> *)loginFields
{
    return @[[[VLCNetworkServerLoginInformationField alloc] initWithType:VLCNetworkServerLoginInformationFieldTypeFile
                                                              identifier:VLCSFTPPrivateKeyFieldIdentifier
                                                                   label:NSLocalizedString(@"SFTP_PRIVATE_KEY_OPTIONAL", nil)
                                                               textValue:nil],
             [[VLCNetworkServerLoginInformationField alloc] initWithType:VLCNetworkServerLoginInformationFieldTypeFile
                                                              identifier:VLCSFTPPublicKeyFieldIdentifier
                                                                   label:NSLocalizedString(@"SFTP_PUBLIC_KEY_OPTIONAL", nil)
                                                               textValue:nil]];
}

+ (nullable VLCNetworkServerLoginInformationField *)fieldWithIdentifier:(NSString *)identifier
                                                                ofLogin:(VLCNetworkServerLoginInformation *)login
{
    for (VLCNetworkServerLoginInformationField *field in login.additionalFields) {
        if ([field.identifier isEqualToString:identifier]) {
            return field;
        }
    }
    return nil;
}

+ (void)setPrivateKey:(nullable NSString *)privateKey
            publicKey:(nullable NSString *)publicKey
              ofLogin:(VLCNetworkServerLoginInformation *)login
{
    [self fieldWithIdentifier:VLCSFTPPrivateKeyFieldIdentifier ofLogin:login].textValue = privateKey;
    [self fieldWithIdentifier:VLCSFTPPublicKeyFieldIdentifier ofLogin:login].textValue = publicKey;
}

#pragma mark - import

+ (BOOL)importPrivateKeyAtURL:(NSURL *)privateKeyURL
                 publicKeyURL:(NSURL *)publicKeyURL
                    intoLogin:(VLCNetworkServerLoginInformation *)login
                        error:(NSError **)error
{
    NSString *privateKey = [self keyTextAtURL:privateKeyURL];
    NSString *publicKey = publicKeyURL ? [self keyTextAtURL:publicKeyURL] : nil;

    NSString *failure;
    if (!privateKey || (publicKeyURL && !publicKey)) {
        failure = NSLocalizedString(@"SFTP_PRIVATE_KEY_UNREADABLE", nil);
    } else {
        failure = [self failureForPrivateKey:privateKey publicKey:publicKey];
    }

    if (failure) {
        if (error) {
            *error = [NSError errorWithDomain:NSCocoaErrorDomain
                                         code:NSFileReadCorruptFileError
                                     userInfo:@{ NSLocalizedDescriptionKey : failure }];
        }
        return NO;
    }

    [self setPrivateKey:privateKey publicKey:publicKey ofLogin:login];
    return YES;
}

+ (void)removeKeyFromLogin:(VLCNetworkServerLoginInformation *)login
{
    [self setPrivateKey:nil publicKey:nil ofLogin:login];
}

+ (nullable NSString *)keyTextAtURL:(NSURL *)url
{
    NSNumber *fileSize = nil;
    [url getResourceValue:&fileSize forKey:NSURLFileSizeKey error:nil];
    if (fileSize.unsignedLongLongValue == 0 || fileSize.unsignedLongLongValue > VLCSFTPKeyMaximumSize) {
        return nil;
    }
    return [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil];
}

+ (nullable NSString *)failureForPrivateKey:(NSString *)privateKey publicKey:(nullable NSString *)publicKey
{
    if ([privateKey containsString:@"-----BEGIN OPENSSH PRIVATE KEY-----"]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_OPENSSH", nil);
    }
    if (![privateKey containsString:@"PRIVATE KEY-----"]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_NOT_A_KEY", nil);
    }
    if (![privateKey containsString:@"-----BEGIN RSA PRIVATE KEY-----"]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_UNSUPPORTED", nil);
    }
    if ([privateKey containsString:@"Proc-Type: 4,ENCRYPTED"]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_ENCRYPTED", nil);
    }
    if (![publicKey hasPrefix:@"ssh-rsa "]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_NO_PUBLIC_KEY", nil);
    }
    return nil;
}

#pragma mark - temporary files

+ (NSString *)temporaryKeysDirectory
{
    return [NSTemporaryDirectory() stringByAppendingPathComponent:VLCSFTPTemporaryKeysDirectoryName];
}

+ (nullable NSString *)temporaryPathForKeyOfLogin:(VLCNetworkServerLoginInformation *)login
{
    NSString *privateKey = [self fieldWithIdentifier:VLCSFTPPrivateKeyFieldIdentifier ofLogin:login].textValue;
    NSString *publicKey = [self fieldWithIdentifier:VLCSFTPPublicKeyFieldIdentifier ofLogin:login].textValue;
    if (privateKey.length == 0 || publicKey.length == 0) {
        return nil;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *directory = [self temporaryKeysDirectory];
    if (![fileManager createDirectoryAtPath:directory
                withIntermediateDirectories:YES
                                 attributes:@{ NSFilePosixPermissions : @(0700),
                                               NSFileProtectionKey : NSFileProtectionCompleteUntilFirstUserAuthentication }
                                      error:nil]) {
        return nil;
    }

    NSString *path = [directory stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
    NSDictionary *fileAttributes = @{ NSFilePosixPermissions : @(0600),
                                      NSFileProtectionKey : NSFileProtectionCompleteUntilFirstUserAuthentication };
    if (![fileManager createFileAtPath:path
                              contents:[privateKey dataUsingEncoding:NSUTF8StringEncoding]
                            attributes:fileAttributes]
        || ![fileManager createFileAtPath:[path stringByAppendingPathExtension:@"pub"]
                                 contents:[publicKey dataUsingEncoding:NSUTF8StringEncoding]
                               attributes:fileAttributes]) {
        return nil;
    }
    return path;
}

+ (void)removeTemporaryKeys
{
    [[NSFileManager defaultManager] removeItemAtPath:[self temporaryKeysDirectory] error:nil];
}

@end
