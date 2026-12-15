#import "ABShopeeMarkets.h"

@implementation ABShopeeMarket
@end

NSString *const ABShopeeSevenBundleIdentifier = @"com.local.appbackup.shopee-seven";

@implementation ABShopeeMarkets

+ (ABShopeeMarket *)market:(NSString *)bundleIdentifier name:(NSString *)name {
    ABShopeeMarket *market = [ABShopeeMarket new];
    market.bundleIdentifier = bundleIdentifier;
    market.name = name;
    return market;
}

+ (NSArray<ABShopeeMarket *> *)countries {
    return @[
        [self market:@"com.beeasy.shopee.sg" name:@"新加坡"],
        [self market:@"com.beeasy.shopee.my" name:@"马来西亚"],
        [self market:@"com.beeasy.shopee.id" name:@"印尼"],
        [self market:@"com.beeasy.shopee.th" name:@"泰国"],
        [self market:@"com.beeasy.shopee.vn" name:@"越南"],
        [self market:@"com.beeasy.shopee.ph" name:@"菲律宾"],
        [self market:@"com.beeasy.shopee.br" name:@"巴西"],
    ];
}

+ (NSString *)countryList {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (ABShopeeMarket *market in [self countries]) {
        [names addObject:market.name];
    }
    return [names componentsJoinedByString:@"、"];
}

@end
