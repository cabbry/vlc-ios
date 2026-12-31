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
static const NSUInteger VLCSFTPComparedModulusLength = 64;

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

#pragma mark - key pair

+ (nullable NSString *)failureForKeyPairOfLogin:(VLCNetworkServerLoginInformation *)login
{
    NSString *privateKey = [self fieldWithIdentifier:VLCSFTPPrivateKeyFieldIdentifier ofLogin:login].textValue;
    NSString *publicKey = [self fieldWithIdentifier:VLCSFTPPublicKeyFieldIdentifier ofLogin:login].textValue;
    if (privateKey.length == 0 && publicKey.length == 0) {
        return nil;
    }
    if (privateKey.length == 0 || publicKey.length == 0) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_INCOMPLETE", nil);
    }
    if (![self privateKey:privateKey matchesPublicKey:publicKey]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_MISMATCH", nil);
    }
    return nil;
}

+ (BOOL)privateKey:(NSString *)privateKey matchesPublicKey:(NSString *)publicKey
{
    NSArray<NSString *> *privateKeyParts = [privateKey componentsSeparatedByString:@"-----"];
    NSUInteger headerIndex = [privateKeyParts indexOfObject:@"BEGIN RSA PRIVATE KEY"];
    NSArray<NSString *> *publicKeyParts = [publicKey componentsSeparatedByString:@" "];
    if (headerIndex == NSNotFound || headerIndex + 1 >= privateKeyParts.count || publicKeyParts.count < 2) {
        return NO;
    }

    NSData *privateKeyData = [[NSData alloc] initWithBase64EncodedString:privateKeyParts[headerIndex + 1]
                                                                 options:NSDataBase64DecodingIgnoreUnknownCharacters];
    NSData *publicKeyData = [[NSData alloc] initWithBase64EncodedString:publicKeyParts[1]
                                                                options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (!privateKeyData || publicKeyData.length < VLCSFTPComparedModulusLength) {
        return NO;
    }

    NSRange modulusEnd = NSMakeRange(publicKeyData.length - VLCSFTPComparedModulusLength, VLCSFTPComparedModulusLength);
    return [privateKeyData rangeOfData:[publicKeyData subdataWithRange:modulusEnd]
                               options:0
                                 range:NSMakeRange(0, privateKeyData.length)].location != NSNotFound;
}

#pragma mark - import

+ (BOOL)importKeysAtURLs:(NSArray<NSURL *> *)urls
               intoLogin:(VLCNetworkServerLoginInformation *)login
                   error:(NSError **)error
{
    NSString *privateKey = nil;
    NSString *publicKey = nil;
    NSString *failure = nil;
    for (NSURL *url in urls) {
        NSString *key = [self keyTextAtURL:url];
        BOOL isPrivateKey = [key containsString:@"PRIVATE KEY-----"];
        BOOL isPublicKey = [key hasPrefix:@"ssh-"] || [key hasPrefix:@"ecdsa-"];
        if (!key) {
            failure = NSLocalizedString(@"SFTP_PRIVATE_KEY_UNREADABLE", nil);
        } else if (!isPrivateKey && !isPublicKey) {
            failure = NSLocalizedString(@"SFTP_PRIVATE_KEY_NOT_A_KEY", nil);
        } else if ((isPrivateKey && privateKey) || (!isPrivateKey && publicKey)) {
            failure = NSLocalizedString(@"SFTP_PRIVATE_KEY_PICK_ONE_PAIR", nil);
        } else if (isPrivateKey) {
            privateKey = key;
            failure = [self failureForPrivateKey:privateKey];
        } else {
            publicKey = key;
            failure = [self failureForPublicKey:publicKey];
        }

        if (failure) {
            if (error) {
                *error = [NSError errorWithDomain:NSCocoaErrorDomain
                                             code:NSFileReadCorruptFileError
                                         userInfo:@{ NSLocalizedDescriptionKey : failure }];
            }
            return NO;
        }
    }

    if (privateKey) {
        [self fieldWithIdentifier:VLCSFTPPrivateKeyFieldIdentifier ofLogin:login].textValue = privateKey;
    }
    if (publicKey) {
        [self fieldWithIdentifier:VLCSFTPPublicKeyFieldIdentifier ofLogin:login].textValue = publicKey;
    }
    return YES;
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

+ (nullable NSString *)failureForPrivateKey:(NSString *)privateKey
{
    if ([privateKey containsString:@"-----BEGIN OPENSSH PRIVATE KEY-----"]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_OPENSSH", nil);
    }
    if (![privateKey containsString:@"-----BEGIN RSA PRIVATE KEY-----"]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_UNSUPPORTED", nil);
    }
    if ([privateKey containsString:@"Proc-Type: 4,ENCRYPTED"]) {
        return NSLocalizedString(@"SFTP_PRIVATE_KEY_ENCRYPTED", nil);
    }
    return nil;
}

+ (nullable NSString *)failureForPublicKey:(NSString *)publicKey
{
    return [publicKey hasPrefix:@"ssh-rsa "] ? nil : NSLocalizedString(@"SFTP_PRIVATE_KEY_UNSUPPORTED", nil);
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
