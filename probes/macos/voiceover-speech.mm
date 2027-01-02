// Hearing test: does Prism speak through the player's screen reader from inside a Mac program?
//
// Built like the game will use it: a program with a window in front, its main thread running the
// event loop, and one worker thread that owns Prism (external/bg3se Speech.cpp does the same on
// Windows). Prism's VoiceOver backend needs a window, so a plain command line tool falls back to
// AVSpeech and proves nothing.
//
// What should be heard: the first sentence begins, is cut off after two seconds by "Interrupted.",
// and "Finished." follows without cutting anything off. The program then closes by itself.
//
//   clang++ -std=c++20 -fobjc-arc -arch arm64 -I external/prism/include -I <prism build>/generated/include \
//     probes/macos/voiceover-speech.mm -L <prism build> -lprism -framework AppKit \
//     -Wl,-rpath,@loader_path -o build/macos/voiceover-speech
//   build/macos/voiceover-speech ["sentence of your own"]
#import <AppKit/AppKit.h>
#include <prism.h>
#include <chrono>
#include <cstdio>
#include <string>
#include <thread>

static void Wait(double seconds) { std::this_thread::sleep_for(std::chrono::duration<double>(seconds)); }

static void Say(PrismBackend* backend, std::string const& text, bool interrupt)
{
    auto result = prism_backend_speak(backend, text.c_str(), interrupt);
    printf("speak \"%s\": %s\n", text.c_str(), result == PRISM_OK ? "accepted" : prism_error_string(result));
}

static void Test(std::string text)
{
    Wait(3); // let the screen reader finish announcing the window
    if (auto* context = prism_init(nullptr)) {
        if (auto* backend = prism_registry_create_best(context)) {
            printf("backend: %s\n", prism_backend_name(backend));
            Say(backend, text, false);
            Wait(2);
            Say(backend, "Interrupted.", true);
            Wait(2);
            Say(backend, "Finished.", false);
            Wait(3);
            prism_backend_free(backend);
        } else puts("no speech backend could initialize");
        prism_shutdown(context);
    } else puts("prism_init failed");
    dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}

int main(int argc, char** argv)
{
    @autoreleasepool {
        std::string text = argc > 1 ? argv[1] : "This is the speech test of BG3 Access. The sentence is long on "
            "purpose, so that the next one has something to interrupt while it is still being spoken.";
        setvbuf(stdout, nullptr, _IOLBF, 0);
        NSApplication* app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSWindow* window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 480, 120)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.title = @"BG3 Access speech test";
        [window center];
        [window makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];
        std::thread worker(Test, text);
        worker.detach(); // terminate: ends the process; joining here would block the main thread Prism speaks on
        [app run];
    }
}
