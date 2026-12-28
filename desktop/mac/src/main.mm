// shunti IME (Mac 版) の始まり。
//   ShuntiIME             macOS が起動する
//   ShuntiIME --register  入力ソースとして登録する (install.sh が使う)
#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>
#import <InputMethodKit/InputMethodKit.h>

#include <cstring>

#include "core.h"

static NSString* source_id(TISInputSourceRef s) {
    return (__bridge NSString*)static_cast<CFStringRef>(TISGetInputSourceProperty(s, kTISPropertyInputSourceID));
}

static int register_source() {
    NSBundle* b = NSBundle.mainBundle;
    const OSStatus err = TISRegisterInputSource((__bridge CFURLRef)b.bundleURL);
    if (err != noErr) {
        fprintf(stderr, "登録できませんでした (OSStatus %d)\n", int(err));
        return 1;
    }
    NSDictionary* filter = @{(__bridge NSString*)kTISPropertyBundleID : b.bundleIdentifier};
    NSArray* list = CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)filter, true));
    for (id item in list) {
        TISInputSourceRef s = (__bridge TISInputSourceRef)item;
        const OSStatus e = TISEnableInputSource(s);
        printf("%s: %s\n", source_id(s).UTF8String, e == noErr ? "登録しました" : "登録しました (有効にするのは設定から)");
    }
    if (list.count == 0) {
        fprintf(stderr, "登録しましたが、入力ソースの一覧にまだ出ません。ログインし直してください\n");
        return 2;
    }
    return 0;
}

int main(int argc, const char* argv[]) {
    @autoreleasepool {
        if (argc > 1 && std::strcmp(argv[1], "--register") == 0) return register_source();
        NSApplication* app = NSApplication.sharedApplication;
        NSBundle* b = NSBundle.mainBundle;
        static IMKServer* server;   // アプリが終わるまで持つ
        server = [[IMKServer alloc] initWithName:[b objectForInfoDictionaryKey:@"InputMethodConnectionName"]
                                bundleIdentifier:b.bundleIdentifier];
        if (!server) {
            NSLog(@"shunti: IMKServer を作れません");
            return 1;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            shunti::mac::core();   // 最初の 1 打が遅くならないように、先に辞書とモデルを開く
        });
        [app run];
    }
    return 0;
}
