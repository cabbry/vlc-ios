/*****************************************************************************
 * VLC for iOS
 *****************************************************************************
 * Copyright (c) 2015 VideoLAN. All rights reserved.
 * $Id$
 *
 * Authors: Felix Paul Kühne <fkuehne # videolan.org>
 *
 * Refer to the COPYING file of the official project for license.
 *****************************************************************************/

#import <UIKit/UIKit.h>
#include <signal.h>
#import "AppleTVAppDelegate.h"

int main(int argc, char * argv[]) {
    // a write to a connection closed while suspended must fail, not end the app
    signal(SIGPIPE, SIG_IGN);

    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppleTVAppDelegate class]));
    }
}
