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

NSString *const VLCSFTPPrivateKeyStoreErrorDomain = @"VLCSFTPPrivateKeyStoreErrorDomain";

static NSString *const VLCSFTPPrivateKeyStoreDirectoryName = @"SSHKeys";
static NSString *const VLCSFTPPrivateKeyStoreDefaultKeyName = @"id_key";
static NSString *const VLCSFTPOpenSSHKeyMagic = @"openssh-key-v1";
static NSString *const VLCSFTPOpenSSHKeyHeader = @"-----BEGIN OPENSSH PRIVATE KEY-----";
static NSString *const VLCSFTPOpenSSHKeyFooter = @"-----END OPENSSH PRIVATE KEY-----";
static NSString *const VLCSFTPOpenSSHRSAKeyType = @"ssh-rsa";
static NSString *const VLCSFTPPKCS1KeyHeader = @"-----BEGIN RSA PRIVATE KEY-----";
static NSString *const VLCSFTPPKCS1KeyFooter = @"-----END RSA PRIVATE KEY-----";
static NSString *const VLCSFTPPEMDSAKeyHeader = @"-----BEGIN DSA PRIVATE KEY-----";

/* a key is a few kB at most, anything larger is not one */
static const NSUInteger VLCSFTPPrivateKeyMaximumSize = 64 * 1024;

static BOOL VLCSFTPReadUInt32(NSData *data, NSUInteger *offset, uint32_t *value)
{
    if (data.length < sizeof(uint32_t) || *offset > data.length - sizeof(uint32_t)) {
        return NO;
    }

    uint32_t storedValue;
    [data getBytes:&storedValue range:NSMakeRange(*offset, sizeof(storedValue))];
    *value = CFSwapInt32BigToHost(storedValue);
    *offset += sizeof(storedValue);
    return YES;
}

static NSData *VLCSFTPReadData(NSData *data, NSUInteger *offset)
{
    uint32_t length;
    if (!VLCSFTPReadUInt32(data, offset, &length)) {
        return nil;
    }
    if (length > data.length - *offset) {
        return nil;
    }

    NSData *readData = [data subdataWithRange:NSMakeRange(*offset, length)];
    *offset += length;
    return readData;
}

/* big-endian magnitudes, as OpenSSH and DER both store them */

static NSData *VLCSFTPTrimLeadingZeros(NSData *value)
{
    const uint8_t *bytes = value.bytes;
    NSUInteger offset = 0;

    while (offset + 1 < value.length && bytes[offset] == 0) {
        offset++;
    }
    return [value subdataWithRange:NSMakeRange(offset, value.length - offset)];
}

/* minuend -= subtrahend, which is no longer than the minuend and no larger */
static void VLCSFTPSubtractMagnitude(NSMutableData *minuend, NSData *subtrahend)
{
    uint8_t *minuendBytes = minuend.mutableBytes;
    const uint8_t *subtrahendBytes = subtrahend.bytes;
    NSUInteger shift = minuend.length - subtrahend.length;
    int borrow = 0;

    for (NSUInteger index = minuend.length; index-- > 0;) {
        int digit = index >= shift ? subtrahendBytes[index - shift] : 0;
        int value = minuendBytes[index] - digit - borrow;

        borrow = value < 0;
        minuendBytes[index] = (uint8_t)(borrow ? value + 256 : value);
    }
}

/* \return value - 1, nil for a value of zero */
static NSData *VLCSFTPDecrementMagnitude(NSData *value)
{
    NSMutableData *result = [value mutableCopy];
    uint8_t *bytes = result.mutableBytes;
    BOOL borrowed = NO;

    for (NSUInteger index = result.length; index-- > 0;) {
        if (bytes[index] != 0) {
            bytes[index]--;
            borrowed = YES;
            break;
        }
        bytes[index] = 0xFF;
    }
    /* every byte was zero, so the borrow never came back */
    return borrowed ? VLCSFTPTrimLeadingZeros(result) : nil;
}

/* bit by bit: a few hundred bytes at most, once per import */
static NSData *VLCSFTPMagnitudeModulus(NSData *value, NSData *modulus)
{
    modulus = VLCSFTPTrimLeadingZeros(modulus);
    if (!modulus.length || (modulus.length == 1 && ((const uint8_t *)modulus.bytes)[0] == 0)) {
        return nil;
    }

    NSMutableData *remainder = [NSMutableData dataWithLength:modulus.length];
    const uint8_t *valueBytes = value.bytes;
    const uint8_t *modulusBytes = modulus.bytes;
    uint8_t *remainderBytes = remainder.mutableBytes;

    for (NSUInteger index = 0; index < value.length; index++) {
        for (int bit = 7; bit >= 0; bit--) {
            int carry = (valueBytes[index] >> bit) & 1;

            for (NSUInteger position = remainder.length; position-- > 0;) {
                int shifted = (remainderBytes[position] << 1) | carry;
                remainderBytes[position] = (uint8_t)shifted;
                carry = shifted >> 8;
            }

            /* as long as the modulus, so the bytes compare like the numbers */
            if (carry || memcmp(remainderBytes, modulusBytes, modulus.length) >= 0) {
                VLCSFTPSubtractMagnitude(remainder, modulus);
            }
        }
    }

    return VLCSFTPTrimLeadingZeros(remainder);
}

static NSData *VLCSFTPDERLength(NSUInteger length)
{
    if (length < 0x80) {
        uint8_t shortForm = (uint8_t)length;
        return [NSData dataWithBytes:&shortForm length:1];
    }

    uint8_t digits[sizeof(NSUInteger)];
    NSUInteger count = 0;
    for (NSUInteger value = length; value > 0; value >>= 8) {
        digits[count++] = (uint8_t)(value & 0xFF);
    }

    uint8_t longForm = (uint8_t)(0x80 | count);
    NSMutableData *encoded = [NSMutableData dataWithBytes:&longForm length:1];
    while (count-- > 0) {
        [encoded appendBytes:&digits[count] length:1];
    }
    return encoded;
}

static NSData *VLCSFTPDERInteger(NSData *magnitude)
{
    NSData *trimmed = VLCSFTPTrimLeadingZeros(magnitude);
    NSMutableData *contents = [NSMutableData data];
    uint8_t zero = 0;

    if (!trimmed.length) {
        trimmed = [NSData dataWithBytes:&zero length:1];
    }
    /* DER integers are signed, so a leading bit of 1 needs a padding byte */
    if (((const uint8_t *)trimmed.bytes)[0] & 0x80) {
        [contents appendBytes:&zero length:1];
    }
    [contents appendData:trimmed];

    uint8_t tag = 0x02;
    NSMutableData *encoded = [NSMutableData dataWithBytes:&tag length:1];
    [encoded appendData:VLCSFTPDERLength(contents.length)];
    [encoded appendData:contents];
    return encoded;
}

static NSData *VLCSFTPDERSequence(NSData *contents)
{
    uint8_t tag = 0x30;
    NSMutableData *encoded = [NSMutableData dataWithBytes:&tag length:1];

    [encoded appendData:VLCSFTPDERLength(contents.length)];
    [encoded appendData:contents];
    return encoded;
}

static NSError *VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorCode code)
{
    NSString *description;
    switch (code) {
        case VLCSFTPPrivateKeyStoreErrorInvalidKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_NOT_A_KEY", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorEncryptedKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_ENCRYPTED", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorMissingPublicKey:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_NO_PUBLIC_KEY", nil);
            break;
        case VLCSFTPPrivateKeyStoreErrorUnsupportedKeyType:
            description = NSLocalizedString(@"SFTP_PRIVATE_KEY_UNSUPPORTED_TYPE", nil);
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

#pragma mark - API

- (NSString *)importPrivateKeyAtURL:(NSURL *)privateKeyURL
                       publicKeyURL:(NSURL *)publicKeyURL
                              error:(NSError **)error
{
    NSData *privateKey = [self keyDataAtURL:privateKeyURL];
    if (!privateKey) {
        if (error) {
            *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorUnreadableFile);
        }
        return nil;
    }

    NSString *privateKeyText = [[NSString alloc] initWithData:privateKey encoding:NSUTF8StringEncoding];
    if (![privateKeyText containsString:@"PRIVATE KEY-----"]) {
        if (error) {
            *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorInvalidKey);
        }
        return nil;
    }

    /* libvlc hands no passphrase to libssh2, so such a key could never be used */
    if ([self isEncryptedPrivateKey:privateKeyText]) {
        if (error) {
            *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorEncryptedKey);
        }
        return nil;
    }

    /* libssh2 on libgcrypt reads PKCS#1 and PEM DSA keys only */
    NSData *privateKeyToStore = privateKey;
    if ([privateKeyText containsString:VLCSFTPOpenSSHKeyHeader]) {
        NSString *keyType = [self openSSHKeyTypeFromPrivateKey:privateKeyText];
        if (!keyType) {
            if (error) {
                *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorInvalidKey);
            }
            return nil;
        }

        /* that same libssh2 signs with RSA alone */
        if (![keyType isEqualToString:VLCSFTPOpenSSHRSAKeyType]) {
            if (error) {
                *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorUnsupportedKeyType);
            }
            return nil;
        }

        privateKeyToStore = [self PKCS1PrivateKeyFromOpenSSHPrivateKey:privateKeyText];
        if (!privateKeyToStore) {
            if (error) {
                *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorInvalidKey);
            }
            return nil;
        }
    } else if (![privateKeyText containsString:VLCSFTPPKCS1KeyHeader]
               && ![privateKeyText containsString:VLCSFTPPEMDSAKeyHeader]) {
        if (error) {
            *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorUnsupportedKeyType);
        }
        return nil;
    }

    NSData *publicKey;
    if (publicKeyURL) {
        publicKey = [self keyDataAtURL:publicKeyURL];
        if (!publicKey) {
            if (error) {
                *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorUnreadableFile);
            }
            return nil;
        }
    } else {
        publicKey = [self publicKeyFromOpenSSHPrivateKey:privateKeyText];
        if (!publicKey) {
            if (error) {
                *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorMissingPublicKey);
            }
            return nil;
        }
    }

    NSString *name = [self storePrivateKey:privateKeyToStore
                                 publicKey:publicKey
                             preferredName:privateKeyURL.lastPathComponent];
    if (!name && error) {
        *error = VLCSFTPPrivateKeyStoreError(VLCSFTPPrivateKeyStoreErrorStorageFailure);
    }
    return name;
}

- (NSString *)pathForKeyNamed:(NSString *)name
{
    if (!name.length || [name containsString:@"/"]) {
        return nil;
    }

    NSString *path = [[self storeDirectory] stringByAppendingPathComponent:name];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return nil;
    }
    return path;
}

- (void)removeKeyNamed:(NSString *)name
{
    NSString *path = [self pathForKeyNamed:name];
    if (!path) {
        return;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    [fileManager removeItemAtPath:path error:nil];
    [fileManager removeItemAtPath:[path stringByAppendingPathExtension:@"pub"] error:nil];
}

#pragma mark - storage

- (NSString *)storeDirectory
{
    NSString *libraryDirectory = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [libraryDirectory stringByAppendingPathComponent:VLCSFTPPrivateKeyStoreDirectoryName];
}

- (NSData *)keyDataAtURL:(NSURL *)url
{
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data.length || data.length > VLCSFTPPrivateKeyMaximumSize) {
        return nil;
    }
    return data;
}

/* the path ends up in a libvlc option string, so keep the name plain */
- (NSString *)sanitizedNameForName:(NSString *)name
{
    NSCharacterSet *unwantedCharacters = [[NSCharacterSet characterSetWithCharactersInString:
                                           @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."] invertedSet];
    NSString *sanitizedName = [[name componentsSeparatedByCharactersInSet:unwantedCharacters] componentsJoinedByString:@""];

    while ([sanitizedName hasPrefix:@"."]) {
        sanitizedName = [sanitizedName substringFromIndex:1];
    }
    if ([sanitizedName.pathExtension isEqualToString:@"pub"]) {
        sanitizedName = [sanitizedName stringByDeletingPathExtension];
    }

    return sanitizedName.length ? sanitizedName : VLCSFTPPrivateKeyStoreDefaultKeyName;
}

- (NSString *)storePrivateKey:(NSData *)privateKey
                    publicKey:(NSData *)publicKey
                preferredName:(NSString *)preferredName
{
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *directory = [self storeDirectory];
    NSDictionary *attributes = @{ NSFilePosixPermissions : @(0700),
                                  NSFileProtectionKey : NSFileProtectionCompleteUntilFirstUserAuthentication };

    if (![fileManager fileExistsAtPath:directory]
        && ![fileManager createDirectoryAtPath:directory
                   withIntermediateDirectories:YES
                                    attributes:attributes
                                         error:nil]) {
        return nil;
    }

    /* a key belongs to its server, so never overwrite another one */
    NSString *baseName = [self sanitizedNameForName:preferredName];
    NSString *name = baseName;
    for (NSUInteger counter = 1; [fileManager fileExistsAtPath:[directory stringByAppendingPathComponent:name]]; counter++) {
        name = [NSString stringWithFormat:@"%@-%lu", baseName, (unsigned long)counter];
    }

    NSString *path = [directory stringByAppendingPathComponent:name];
    attributes = @{ NSFilePosixPermissions : @(0600),
                    NSFileProtectionKey : NSFileProtectionCompleteUntilFirstUserAuthentication };
    if (![fileManager createFileAtPath:path contents:privateKey attributes:attributes]) {
        return nil;
    }
    if (![fileManager createFileAtPath:[path stringByAppendingPathExtension:@"pub"]
                              contents:publicKey
                            attributes:attributes]) {
        [fileManager removeItemAtPath:path error:nil];
        return nil;
    }

    return name;
}

#pragma mark - key parsing

- (BOOL)isEncryptedPrivateKey:(NSString *)privateKeyText
{
    if ([privateKeyText containsString:@"Proc-Type: 4,ENCRYPTED"]
        || [privateKeyText containsString:@"BEGIN ENCRYPTED PRIVATE KEY"]) {
        return YES;
    }

    NSData *container = [self openSSHContainerFromPrivateKey:privateKeyText];
    if (!container) {
        return NO;
    }

    NSUInteger offset = VLCSFTPOpenSSHKeyMagic.length + 1;
    NSData *cipherNameData = VLCSFTPReadData(container, &offset);
    if (!cipherNameData) {
        return NO;
    }

    NSString *cipherName = [[NSString alloc] initWithData:cipherNameData encoding:NSASCIIStringEncoding];
    return cipherName && ![cipherName isEqualToString:@"none"];
}

/* \return the decoded OpenSSH container, nil for another format */
- (NSData *)openSSHContainerFromPrivateKey:(NSString *)privateKeyText
{
    NSRange headerRange = [privateKeyText rangeOfString:VLCSFTPOpenSSHKeyHeader];
    if (headerRange.location == NSNotFound) {
        return nil;
    }

    NSUInteger payloadLocation = NSMaxRange(headerRange);
    NSRange footerRange = [privateKeyText rangeOfString:VLCSFTPOpenSSHKeyFooter
                                                options:0
                                                  range:NSMakeRange(payloadLocation, privateKeyText.length - payloadLocation)];
    if (footerRange.location == NSNotFound) {
        return nil;
    }

    NSString *payload = [privateKeyText substringWithRange:NSMakeRange(payloadLocation, footerRange.location - payloadLocation)];
    NSData *container = [[NSData alloc] initWithBase64EncodedString:payload
                                                           options:NSDataBase64DecodingIgnoreUnknownCharacters];

    NSData *magic = [VLCSFTPOpenSSHKeyMagic dataUsingEncoding:NSASCIIStringEncoding];
    if (container.length <= magic.length
        || ![[container subdataWithRange:NSMakeRange(0, magic.length)] isEqualToData:magic]) {
        return nil;
    }

    return container;
}

/* \return the public key an OpenSSH private key file carries in clear text */
- (NSData *)openSSHPublicKeyBlobFromPrivateKey:(NSString *)privateKeyText
{
    NSData *container = [self openSSHContainerFromPrivateKey:privateKeyText];
    if (!container) {
        return nil;
    }

    NSUInteger offset = VLCSFTPOpenSSHKeyMagic.length + 1;
    uint32_t keyCount = 0;
    if (!VLCSFTPReadData(container, &offset)                /* cipher name */
        || !VLCSFTPReadData(container, &offset)             /* kdf name */
        || !VLCSFTPReadData(container, &offset)             /* kdf options */
        || !VLCSFTPReadUInt32(container, &offset, &keyCount)
        || keyCount < 1) {
        return nil;
    }

    return VLCSFTPReadData(container, &offset);
}

/* \return the algorithm of an OpenSSH key, nil for a key in another format */
- (NSString *)openSSHKeyTypeFromPrivateKey:(NSString *)privateKeyText
{
    NSData *publicKey = [self openSSHPublicKeyBlobFromPrivateKey:privateKeyText];
    if (!publicKey) {
        return nil;
    }

    NSUInteger offset = 0;
    NSData *keyTypeData = VLCSFTPReadData(publicKey, &offset);
    NSString *keyType = keyTypeData ? [[NSString alloc] initWithData:keyTypeData encoding:NSASCIIStringEncoding] : nil;
    return keyType.length ? keyType : nil;
}

/* gives a key imported on its own the .pub file libvlc expects */
- (NSData *)publicKeyFromOpenSSHPrivateKey:(NSString *)privateKeyText
{
    NSData *publicKey = [self openSSHPublicKeyBlobFromPrivateKey:privateKeyText];
    NSString *keyType = [self openSSHKeyTypeFromPrivateKey:privateKeyText];
    if (!publicKey || !keyType) {
        return nil;
    }

    NSString *authorizedKey = [NSString stringWithFormat:@"%@ %@ vlc-ios\n",
                               keyType, [publicKey base64EncodedStringWithOptions:0]];
    return [authorizedKey dataUsingEncoding:NSASCIIStringEncoding];
}

/* rewrites an unencrypted OpenSSH RSA key as the PKCS#1 key libssh2 reads */
- (NSData *)PKCS1PrivateKeyFromOpenSSHPrivateKey:(NSString *)privateKeyText
{
    NSData *container = [self openSSHContainerFromPrivateKey:privateKeyText];
    if (!container) {
        return nil;
    }

    NSUInteger offset = VLCSFTPOpenSSHKeyMagic.length + 1;
    uint32_t keyCount = 0;
    if (!VLCSFTPReadData(container, &offset)                /* cipher name */
        || !VLCSFTPReadData(container, &offset)             /* kdf name */
        || !VLCSFTPReadData(container, &offset)             /* kdf options */
        || !VLCSFTPReadUInt32(container, &offset, &keyCount)
        || keyCount != 1
        || !VLCSFTPReadData(container, &offset)) {          /* public key */
        return nil;
    }

    NSData *section = VLCSFTPReadData(container, &offset);
    if (!section) {
        return nil;
    }

    NSUInteger sectionOffset = 0;
    uint32_t firstCheck = 0;
    uint32_t secondCheck = 0;
    if (!VLCSFTPReadUInt32(section, &sectionOffset, &firstCheck)
        || !VLCSFTPReadUInt32(section, &sectionOffset, &secondCheck)
        /* OpenSSH writes them alike: a mismatch means a damaged section */
        || firstCheck != secondCheck
        || !VLCSFTPReadData(section, &sectionOffset)) {     /* key type */
        return nil;
    }

    NSData *modulus = VLCSFTPReadData(section, &sectionOffset);
    NSData *publicExponent = VLCSFTPReadData(section, &sectionOffset);
    NSData *privateExponent = VLCSFTPReadData(section, &sectionOffset);
    NSData *coefficient = VLCSFTPReadData(section, &sectionOffset);
    NSData *firstPrime = VLCSFTPReadData(section, &sectionOffset);
    NSData *secondPrime = VLCSFTPReadData(section, &sectionOffset);
    /* a length of zero reads as a valid empty string, so check all six */
    if (!modulus.length || !publicExponent.length || !privateExponent.length
        || !coefficient.length || !firstPrime.length || !secondPrime.length) {
        return nil;
    }

    NSData *firstExponent = VLCSFTPMagnitudeModulus(privateExponent,
                                                    VLCSFTPDecrementMagnitude(firstPrime));
    NSData *secondExponent = VLCSFTPMagnitudeModulus(privateExponent,
                                                     VLCSFTPDecrementMagnitude(secondPrime));
    if (!firstExponent || !secondExponent) {
        return nil;
    }

    uint8_t version = 0;
    NSMutableData *contents = [NSMutableData data];
    [contents appendData:VLCSFTPDERInteger([NSData dataWithBytes:&version length:1])];
    for (NSData *integer in @[ modulus, publicExponent, privateExponent,
                               firstPrime, secondPrime, firstExponent,
                               secondExponent, coefficient ]) {
        [contents appendData:VLCSFTPDERInteger(integer)];
    }

    NSString *body = [VLCSFTPDERSequence(contents) base64EncodedStringWithOptions:
                      NSDataBase64Encoding64CharacterLineLength | NSDataBase64EncodingEndLineWithLineFeed];
    NSString *keyText = [NSString stringWithFormat:@"%@\n%@\n%@\n",
                         VLCSFTPPKCS1KeyHeader, body, VLCSFTPPKCS1KeyFooter];
    return [keyText dataUsingEncoding:NSASCIIStringEncoding];
}

@end
