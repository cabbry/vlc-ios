/*****************************************************************************
 * VLCNetworkServerBrowserVLCMedia+FTP.m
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

#import "VLCNetworkServerBrowserVLCMedia+SFTP.h"
#import "VLCNetworkServerLoginInformation.h"
#import "VLCSFTPPrivateKeyStore.h"

NSString *const VLCNetworkServerProtocolIdentifierSFTP = @"SFTP";

@implementation VLCNetworkServerBrowserVLCMedia (SFTP)

+ (void)registerSFTPLoginInformation
{
    VLCNetworkServerLoginInformation *login = [[VLCNetworkServerLoginInformation alloc] init];
    login.protocolIdentifier = VLCNetworkServerProtocolIdentifierSFTP;
    login.additionalFields = [VLCSFTPPrivateKeyStore loginFields];

    [VLCNetworkServerLoginInformation registerTemplateLoginInformation:login];
}

+ (instancetype)SFTPNetworkServerBrowserWithLogin:(VLCNetworkServerLoginInformation *)login
{
    NSString *path = [NSString stringWithFormat:@"//%@", login.address];
    NSURLComponents *components = [[NSURLComponents alloc] initWithString:path];
    components.scheme = @"sftp";
    components.port = login.port;
    NSURL *url = components.URL;

    return [self SFTPNetworkServerBrowserWithURL:url
                                        username:login.username
                                        password:login.password
                                  privateKeyPath:[VLCSFTPPrivateKeyStore temporaryPathForKeyOfLogin:login]];
}

+ (instancetype)SFTPNetworkServerBrowserWithURL:(NSURL *)url username:(NSString *)username password:(NSString *)password privateKeyPath:(NSString *)privateKeyPath
{
	VLCMedia *media = [VLCMedia mediaWithURL:url];
	NSMutableDictionary *mediaOptions = [@{@"sftp-user" : username ?: @"",
                                           @"sftp-pwd" : password ?: @""} mutableCopy];
	if (privateKeyPath) {
		mediaOptions[@"sftp-privatekey"] = privateKeyPath;
	}
	[media addOptions:mediaOptions];
	return [[self alloc] initWithMedia:media options:mediaOptions];
}
@end
