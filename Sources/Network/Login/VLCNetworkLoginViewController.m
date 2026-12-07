/*****************************************************************************
 * VLCNetworkLoginViewController.m
 * VLC for iOS
 *****************************************************************************
 * Copyright (c) 2013-2015, 2021 VideoLAN. All rights reserved.
 * $Id$
 *
 * Authors: Felix Paul Kühne <fkuehne # videolan.org>
 *          Pierre SAGASPE <pierre.sagaspe # me.com>
 *          Vincent L. Cone <vincent.l.cone # tuta.io>
 *
 * Refer to the COPYING file of the official project for license.
 *****************************************************************************/

#import "VLCNetworkLoginViewController.h"
#import "VLCPlexWebAPI.h"

#import "VLCNetworkLoginDataSource.h"
#import "VLCNetworkLoginDataSourceProtocol.h"
#import "VLCNetworkLoginDataSourceLogin.h"
#import "VLCNetworkLoginDataSourceSavedLogins.h"
#import "VLCNetworkServerLoginInformation.h"
#import "VLCSFTPPrivateKeyStore.h"
#import "VLCSavedServerList.h"
#import "VLCAppCoordinator.h"
#import "VLC-Swift.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// for protocol identifier
#import "VLCLocalNetworkServiceBrowserPlex.h"
#import "VLCNetworkServerBrowserVLCMedia+FTP.h"
#import "VLCNetworkServerBrowserVLCMedia+SFTP.h"
#import "VLCNetworkServerBrowserVLCMedia+WebDAV.h"
#import "VLCLocalNetworkServiceBrowserDSM.h"
#import "VLCLocalNetworkServiceBrowserNFS.h"

@interface VLCNetworkLoginViewController () <UITextFieldDelegate, UIDocumentPickerDelegate, VLCNetworkLoginDataSourceProtocolDelegate, VLCNetworkLoginDataSourceLoginDelegate, VLCNetworkLoginDataSourceSavedLoginsDelegate>

@property (nonatomic) VLCNetworkLoginDataSource *dataSource;
@property (nonatomic) VLCNetworkLoginDataSourceProtocol *protocolDataSource;
@property (nonatomic) VLCNetworkLoginDataSourceLogin *loginDataSource;
@property (nonatomic) VLCNetworkLoginDataSourceSavedLogins *savedLoginsDataSource;

@property (nonatomic, weak) IBOutlet UITableView *tableView;

@end

@implementation VLCNetworkLoginViewController

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.modalPresentationStyle = UIModalPresentationFormSheet;

    self.title = NSLocalizedString(@"CONNECT_TO_SERVER", nil);

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeDidChange) name:kVLCThemeDidChangeNotification object:nil];
    [self themeDidChange];

    self.protocolDataSource = [[VLCNetworkLoginDataSourceProtocol alloc] init];
    self.protocolDataSource.delegate = self;
    self.protocolDataSource.protocol = [self protocolForProtocolIdentifier:self.loginInformation.protocolIdentifier];
    self.loginDataSource = [[VLCNetworkLoginDataSourceLogin alloc] init];
    self.loginDataSource.loginInformation = self.loginInformation;
    self.loginDataSource.delegate = self;
    self.savedLoginsDataSource = [[VLCNetworkLoginDataSourceSavedLogins alloc] init];
    self.savedLoginsDataSource.delegate = self;

    VLCNetworkLoginDataSource *dataSource = [[VLCNetworkLoginDataSource alloc] init];
    dataSource.dataSources = @[self.protocolDataSource, self.loginDataSource, self.savedLoginsDataSource];
    [dataSource configureWithTableView:self.tableView];
    self.dataSource = dataSource;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
                                              initWithTitle:NSLocalizedString(@"BUTTON_CONNECT", nil)
                                              style:UIBarButtonItemStylePlain
                                              target:self
                                              action:@selector(connectLoginDataSource)];
    self.navigationItem.rightBarButtonItem.enabled = NO;
    self.navigationItem.rightBarButtonItem.tintColor = PresentationTheme.current.colors.orangeUI;

    UINavigationBarAppearance *navigationBarAppearance = [VLCAppearanceManager navigationbarAppearance];
    self.navigationController.navigationBar.standardAppearance = navigationBarAppearance;
    self.navigationController.navigationBar.scrollEdgeAppearance = navigationBarAppearance;
}

- (UIStatusBarStyle)preferredStatusBarStyle
{
    return PresentationTheme.current.colors.statusBarStyle;
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

#pragma mark -

- (VLCServerProtocol)protocolForProtocolIdentifier:(NSString *)protocolIdentifier
{
    VLCServerProtocol protocol = VLCServerProtocolUndefined;
    if ([protocolIdentifier isEqualToString:VLCNetworkServerProtocolIdentifierFTP]) {
        protocol = VLCServerProtocolFTP;
    } else if ([protocolIdentifier isEqualToString:VLCNetworkServerProtocolIdentifierSMB]) {
        protocol = VLCServerProtocolSMB;
    } else if ([protocolIdentifier isEqualToString:VLCNetworkServerProtocolIdentifierPlex]) {
        protocol = VLCServerProtocolPLEX;
    } else if ([protocolIdentifier isEqualToString:VLCNetworkServerProtocolIdentifierNFS]) {
        protocol = VLCServerProtocolNFS;
    } else if ([protocolIdentifier isEqualToString:VLCNetworkServerProtocolIdentifierSFTP]) {
        protocol = VLCServerProtocolSFTP;
    } else if ([protocolIdentifier isEqualToString:VLCNetworkServerProtocolIdentifierWebDAV]) {
        protocol = VLCServerProtocolWebDAV;
    }
    return protocol;
}

- (nullable NSString *)protocolIdentifierForProtocol:(VLCServerProtocol)protocol
{
    NSString *protocolIdentifier = nil;
    switch (protocol) {
        case VLCServerProtocolFTP:
        {
            protocolIdentifier = VLCNetworkServerProtocolIdentifierFTP;
            break;
        }
        case VLCServerProtocolPLEX:
        {
            protocolIdentifier = VLCNetworkServerProtocolIdentifierPlex;
            break;
        }
        case VLCServerProtocolSMB:
        {
            protocolIdentifier = VLCNetworkServerProtocolIdentifierSMB;
            break;
        }
        case VLCServerProtocolNFS:
        {
            protocolIdentifier = VLCNetworkServerProtocolIdentifierNFS;
            break;
        }
        case VLCServerProtocolSFTP:
        {
            protocolIdentifier = VLCNetworkServerProtocolIdentifierSFTP;
            break;
        }
        case VLCServerProtocolWebDAV:
        {
            protocolIdentifier = VLCNetworkServerProtocolIdentifierWebDAV;
            break;
        }
        default:
            break;
    }
    return protocolIdentifier;
}

- (void)setLoginInformation:(VLCNetworkServerLoginInformation *)loginInformation
{
    if (loginInformation.protocolIdentifier == nil) {
        loginInformation.protocolIdentifier = VLCNetworkServerProtocolIdentifierSMB;
        VLCNetworkServerLoginInformationField *workgroupField = [[VLCNetworkServerLoginInformationField alloc]
                                                                 initWithType:VLCNetworkServerLoginInformationFieldTypeText
                                                                 identifier:@"VLCLocalNetworkServiceDSMWorkgroup"
                                                                 label:NSLocalizedString(@"DSM_WORKGROUP", nil)
                                                                 textValue:@"WORKGROUP"];


        loginInformation.additionalFields = @[workgroupField];
    }
    _loginInformation = loginInformation;
    self.protocolDataSource.protocol = [self protocolForProtocolIdentifier:loginInformation.protocolIdentifier];
    self.loginDataSource.loginInformation = loginInformation;
}

- (void)themeDidChange
{
    self.view.backgroundColor = PresentationTheme.current.colors.background;
    self.tableView.backgroundColor = PresentationTheme.current.colors.background;
    self.tableView.separatorColor = PresentationTheme.current.colors.background;
}

#pragma mark - VLCNetworkLoginDataSourceProtocolDelegate
- (void)protocolDidChange:(VLCNetworkLoginDataSourceProtocol *)protocolSection
{
    NSString *protocolIdentifier = [self protocolIdentifierForProtocol:protocolSection.protocol];
    VLCNetworkServerLoginInformation *login = [VLCNetworkServerLoginInformation newLoginInformationForProtocol:protocolIdentifier];
    login.address = self.loginInformation.address;
    login.username = self.loginInformation.username;
    login.password = self.loginInformation.password;
    self.loginDataSource.loginInformation = login;
}

#pragma mark - VLCNetworkLoginDataSourceLoginDelegate

- (void)saveLoginDataSource:(VLCNetworkLoginDataSourceLogin *)dataSource
{
    [self.view endEditing:YES];

    if (!self.protocolSelected)
        return;

    VLCNetworkServerLoginInformation *login = dataSource.loginInformation;

    if (!login.address || login.address.length == 0) {
        NSString *title = NSLocalizedString(@"SERVER", nil);
        NSString *message = NSLocalizedString(@"ENTER_SERVER_ADDRESS", nil);
        [VLCAlertViewController alertViewManagerWithTitle:title
                                             errorMessage:message
                                           viewController:self];
        [self.tableView deselectRowAtIndexPath:self.tableView.indexPathForSelectedRow animated:YES];
        return;
    }

    // TODO: move somewere else?
    // Normalize Plex login
    if ([login.protocolIdentifier isEqualToString:@"plex"]) {
        if (!login.address.length) {
            login.address = @"Account";
        }
        if (!login.port) {
            login.port = @32400;
        }
    }

    self.loginInformation = login;
    NSError *error = nil;
    if (![self.savedLoginsDataSource saveLogin:login error:&error]) {
        [VLCAlertViewController alertViewManagerWithTitle:error.localizedDescription
                                             errorMessage:error.localizedFailureReason
                                           viewController:self];
    }

    [self.tableView deselectRowAtIndexPath:self.tableView.indexPathForSelectedRow animated:YES];
}

- (void)connectLoginDataSource:(VLCNetworkLoginDataSourceLogin *)dataSource
{
    [self.view endEditing:YES];

    if (!self.protocolSelected)
        return;

    VLCNetworkServerLoginInformation *loginInformation = dataSource.loginInformation;
    self.loginInformation = loginInformation;

    if (!self.loginInformation.address || self.loginInformation.address.length == 0)
        return;

    [self.tableView deselectRowAtIndexPath:self.tableView.indexPathForSelectedRow animated:YES];

    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        [self dismissViewControllerAnimated:YES completion:^{
            [self.delegate loginWithLoginViewController:self loginInfo:dataSource.loginInformation];
        }];
    } else {
        [self dismissViewControllerAnimated:NO completion:nil];
        [self.delegate loginWithLoginViewController:self loginInfo:dataSource.loginInformation];
    }
}

- (void)connectLoginDataSource
{
    [self connectLoginDataSource:self.loginDataSource];
}

- (void)canConnect:(BOOL)boolValue
{
    self.navigationItem.rightBarButtonItem.enabled = boolValue;
}

- (BOOL)protocolSelected
{
    if (self.protocolDataSource.protocol == VLCServerProtocolUndefined) {
        [VLCAlertViewController alertViewManagerWithTitle:NSLocalizedString(@"PROTOCOL_NOT_SELECTED", nil)
                                             errorMessage:NSLocalizedString(@"PROTOCOL_NOT_SELECTED", nil)
                                           viewController:self];
        [self.tableView deselectRowAtIndexPath:self.tableView.indexPathForSelectedRow animated:YES];
        return NO;
    }
    return YES;
}

#pragma mark - SSH private key

- (void)selectPrivateKeyForLoginDataSource:(VLCNetworkLoginDataSourceLogin *)dataSource
{
    [self.view endEditing:YES];
    [self.tableView deselectRowAtIndexPath:self.tableView.indexPathForSelectedRow animated:YES];

    NSString *keyName = dataSource.loginInformation.privateKeyName;
    if (!keyName) {
        [self presentPrivateKeyPicker];
        return;
    }

    __weak typeof(self) weakSelf = self;
    VLCAlertButton *replaceButton = [[VLCAlertButton alloc] initWithTitle:NSLocalizedString(@"SFTP_PRIVATE_KEY_REPLACE", nil)
                                                                   action:^(UIAlertAction *action) {
        [weakSelf presentPrivateKeyPicker];
    }];
    VLCAlertButton *removeButton = [[VLCAlertButton alloc] initWithTitle:NSLocalizedString(@"SFTP_PRIVATE_KEY_REMOVE", nil)
                                                                   style:UIAlertActionStyleDestructive
                                                                  action:^(UIAlertAction *action) {
        [weakSelf updatePrivateKeyName:nil];
    }];
    VLCAlertButton *cancelButton = [[VLCAlertButton alloc] initWithTitle:NSLocalizedString(@"BUTTON_CANCEL", nil)
                                                                   style:UIAlertActionStyleCancel
                                                                  action:nil];

    [VLCAlertViewController alertViewManagerWithTitle:NSLocalizedString(@"SFTP_PRIVATE_KEY", nil)
                                         errorMessage:keyName
                                       viewController:self
                                        buttonsAction:@[replaceButton, removeButton, cancelButton]];
}

- (void)presentPrivateKeyPicker
{
    /* keys have no type identifier of their own, and rarely an extension */
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem]
                                                                                                         asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)updatePrivateKeyName:(NSString *)keyName
{
    VLCNetworkServerLoginInformation *login = self.loginDataSource.loginInformation;
    NSString *previousKeyName = login.privateKeyName;
    login.privateKeyName = keyName;

    if (previousKeyName) {
        [self deletePrivateKeyNamedIfUnused:previousKeyName];
    }
    [self.tableView reloadData];
}

/* another saved server may still use the key, so only delete an unused one */
- (void)deletePrivateKeyNamedIfUnused:(NSString *)keyName
{
    VLCSavedServerList *savedServerList = [[VLCAppCoordinator sharedInstance] savedServerList];
    NSUInteger serverCount = savedServerList.serverIdentifiers.count;

    for (NSUInteger index = 0; index < serverCount; index++) {
        VLCNetworkServerLoginInformation *savedLogin = [savedServerList loginAtIndex:index error:nil];
        if ([savedLogin.privateKeyName isEqualToString:keyName]) {
            return;
        }
    }

    [[VLCSFTPPrivateKeyStore sharedStore] removeKeyNamed:keyName];
}

#pragma mark - UIDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    NSURL *privateKeyURL = nil;
    NSURL *publicKeyURL = nil;
    for (NSURL *url in urls) {
        if ([url.pathExtension isEqualToString:@"pub"]) {
            publicKeyURL = url;
        } else {
            privateKeyURL = url;
        }
    }

    NSError *error = nil;
    NSString *keyName = nil;
    if (privateKeyURL) {
        keyName = [[VLCSFTPPrivateKeyStore sharedStore] importPrivateKeyAtURL:privateKeyURL
                                                                 publicKeyURL:publicKeyURL
                                                                        error:&error];
    }

    if (!keyName) {
        NSString *message = error.localizedDescription ?: NSLocalizedString(@"SFTP_PRIVATE_KEY_NOT_A_KEY", nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            [VLCAlertViewController alertViewManagerWithTitle:NSLocalizedString(@"SFTP_PRIVATE_KEY_IMPORT_FAILED", nil)
                                                 errorMessage:message
                                               viewController:self];
        });
        return;
    }

    [self updatePrivateKeyName:keyName];
}

#pragma mark - VLCNetworkLoginDataSourceSavedLoginsDelegate
- (void)loginsDataSource:(VLCNetworkLoginDataSourceSavedLogins *)dataSource selectedLogin:(VLCNetworkServerLoginInformation *)login
{
    self.loginInformation = login;
}

@end
