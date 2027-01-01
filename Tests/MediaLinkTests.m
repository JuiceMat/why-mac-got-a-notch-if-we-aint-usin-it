// Lancé par `./build.sh test`. Inclut le vrai fichier pour atteindre ses fonctions internes.
#import "../Helper/MediaLink.m"

#define CHECK(condition) if (!(condition)) { fprintf(stderr, "ÉCHEC MediaLink : %s\n", #condition); return 1; }

int main(void) {
    @autoreleasepool {
        unichar half[] = {'A', 0xD800, 'B'};
        NSString *broken = [NSString stringWithCharacters:half length:3];
        CHECK(serialize(@"", @[@{@"title": broken}]) == nil);
        CHECK(serialize(@"", @[@{@"title": text(broken)}]) != nil);
        CHECK([text(broken) hasPrefix:@"A"] && [text(broken) hasSuffix:@"B"]);
        CHECK([text(@"Été 🎧 日本") isEqualToString:@"Été 🎧 日本"]);
        CHECK([text(@42) isEqualToString:@""]);
        NSString *longText = [[@"" stringByPaddingToLength:999 withString:@"a" startingAtIndex:0] stringByAppendingString:@"🎧🎧"];
        CHECK(serialize(@"", @[@{@"title": text(longText)}]) != nil && text(longText).length <= 1000);
        puts("OK : MediaLink");
    }
}
