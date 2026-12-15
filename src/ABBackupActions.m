#import "ABBackupActions.h"
#import "ABAppLibrary.h"
#import "ABBackupEngine.h"
#import "ABProgressOverlay.h"
#import "ABShopeeMarkets.h"
#import "ABTarArchive.h"

@interface ABShopeeJob : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong, nullable) ABAppInfo *app;
@property (nonatomic, strong, nullable) ABBackupInfo *backup;
@property (nonatomic, copy, nullable) NSString *skipReason;
@property (nonatomic, copy, nullable) NSURL *outputURL;
@end

@implementation ABShopeeJob
@end

@interface ABShopeeBatch : NSObject
@property (nonatomic) BOOL cancelled;
@property (nonatomic) NSUInteger index;
@property (nonatomic, copy) NSArray<ABShopeeJob *> *jobs;
@property (nonatomic, strong) NSMutableArray<NSString *> *doneNames;
@property (nonatomic, strong) NSMutableArray<NSString *> *notes;
@property (nonatomic, weak) UIViewController *controller;
@property (nonatomic, copy) dispatch_block_t completion;
@property (nonatomic, strong) ABProgressOverlay *overlay;
@property (nonatomic, copy) NSString *actionTitle;
@property (nonatomic) NSInteger kind;
@property (nonatomic) NSUInteger inflight;
@property (nonatomic, strong) NSMutableArray<ABBackupEngine *> *engines;
@property (nonatomic, strong) NSMutableArray<NSString *> *activeNames;
@property (nonatomic) BOOL didFinish;
@property (nonatomic) BOOL packing;
@property (nonatomic, copy) NSURL *tempDirectory;
@end

@implementation ABShopeeBatch
@end

@implementation ABBackupActions

+ (void)presentAlert:(UIAlertController *)alert from:(UIViewController *)controller sourceView:(UIView *)sourceView {
    UIPopoverPresentationController *popover = alert.popoverPresentationController;
    if (popover) {
        UIView *anchor = sourceView ?: controller.view;
        popover.sourceView = anchor;
        popover.sourceRect = CGRectMake(CGRectGetMidX(anchor.bounds), CGRectGetMidY(anchor.bounds), 1, 1);
    }
    [controller presentViewController:alert animated:YES completion:nil];
}

+ (UIView *)hostViewForController:(UIViewController *)controller {
    return controller.view.window ?: controller.view;
}

+ (void)backupApp:(ABAppInfo *)app fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    ABBackupEngine *engine = [ABBackupEngine sharedEngine];
    UIView *host = [self hostViewForController:controller];
    ABProgressOverlay *overlay = [ABProgressOverlay showInView:host title:@"正在备份" cancelHandler:^{
        [engine cancel];
    }];
    [engine backupApp:app options:[ABBackupOptions currentOptions] progress:^(NSString *message, double fraction, uint64_t bytesDone, uint64_t bytesTotal) {
        [overlay updateMessage:message fraction:fraction bytesDone:bytesDone bytesTotal:bytesTotal];
    } completion:^(NSURL *archiveURL, NSError *error) {
        [overlay dismiss];
        if (completion) {
            completion();
        }
        if (error.code == ABErrorCancelled && [error.domain isEqualToString:ABErrorDomain]) {
            return;
        }
        if (error) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有完成备份" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [self presentAlert:alert from:controller sourceView:nil];
            return;
        }
        UINotificationFeedbackGenerator *feedback = [UINotificationFeedbackGenerator new];
        [feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"备份已保存" message:@"文件在「文件」App 的「应用备份」里，文件夹名是 Backups。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"分享" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            ABBackupInfo *info = [ABBackupInfo new];
            info.fileURL = archiveURL;
            info.displayName = app.displayName;
            [self shareBackup:info fromViewController:controller sourceView:controller.view];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
        [self presentAlert:alert from:controller sourceView:nil];
    }];
}

+ (void)confirmCleanApp:(ABAppInfo *)app fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    NSString *message = [NSString stringWithFormat:@"会先退出「%@」。接着会删除缓存、Cookie、WebKit 数据和常见统计目录，并重写偏好设置里的设备标识。文档和已有备份会保留。\n\n系统级 IDFV 和钥匙串里的标识无法通过清理改变。若仍被风控，请删除应用后重装，或换一份备份恢复。", app.displayName];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"一键清理" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"清理" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [self cleanApp:app fromViewController:controller completion:completion];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentAlert:alert from:controller sourceView:nil];
}

+ (void)cleanApp:(ABAppInfo *)app fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    ABBackupEngine *engine = [ABBackupEngine sharedEngine];
    ABProgressOverlay *overlay = [ABProgressOverlay showInView:[self hostViewForController:controller] title:@"正在清理" cancelHandler:^{
        [engine cancel];
    }];
    [engine cleanApp:app progress:^(NSString *message, double fraction, uint64_t bytesDone, uint64_t bytesTotal) {
        [overlay updateMessage:message fraction:fraction bytesDone:bytesDone bytesTotal:bytesTotal];
    } completion:^(NSError *error) {
        [overlay dismiss];
        if (completion) {
            completion();
        }
        if (error.code == ABErrorCancelled && [error.domain isEqualToString:ABErrorDomain]) {
            return;
        }
        if (error) {
            UIAlertController *failure = [UIAlertController alertControllerWithTitle:@"没有清理完" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [failure addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [self presentAlert:failure from:controller sourceView:nil];
            return;
        }
        UINotificationFeedbackGenerator *feedback = [UINotificationFeedbackGenerator new];
        [feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
        UIAlertController *done = [UIAlertController alertControllerWithTitle:@"清理完成" message:[NSString stringWithFormat:@"已清理「%@」的缓存，并重置沙盒内的本地设备标识。请重新打开该应用。", app.displayName] preferredStyle:UIAlertControllerStyleAlert];
        [done addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentAlert:done from:controller sourceView:nil];
    }];
}

+ (void)confirmRestore:(ABBackupInfo *)backup fromViewController:(UIViewController *)controller sourceView:(UIView *)sourceView completion:(dispatch_block_t)completion {
    (void)sourceView;
    if (backup.combined) {
        [self restoreShopeeBundle:backup fromViewController:controller completion:completion];
        return;
    }
    [self restoreBackup:backup fromViewController:controller completion:completion];
}

+ (void)restoreBackup:(ABBackupInfo *)backup fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    ABBackupEngine *engine = [ABBackupEngine sharedEngine];
    ABProgressOverlay *overlay = [ABProgressOverlay showInView:[self hostViewForController:controller] title:@"正在恢复" cancelHandler:^{
        [engine cancel];
    }];
    [overlay setShowsOnlyProgress:YES];
    [engine restoreBackupAtURL:backup.fileURL bundleIdentifier:backup.bundleIdentifier progress:^(NSString *message, double fraction, uint64_t bytesDone, uint64_t bytesTotal) {
        [overlay updateMessage:message fraction:fraction bytesDone:bytesDone bytesTotal:bytesTotal];
    } completion:^(NSArray<NSString *> *warnings, NSError *error) {
        [overlay dismiss];
        if (!error) {
            [ABBackupEngine markBackupUsedAtURL:backup.fileURL];
        }
        if (completion) {
            completion();
        }
        if (error.code == ABErrorCancelled && [error.domain isEqualToString:ABErrorDomain]) {
            return;
        }
        if (error) {
            UINotificationFeedbackGenerator *feedback = [UINotificationFeedbackGenerator new];
            [feedback notificationOccurred:UINotificationFeedbackTypeError];
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有完成恢复" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [self presentAlert:alert from:controller sourceView:nil];
            return;
        }
        UINotificationFeedbackGenerator *feedback = [UINotificationFeedbackGenerator new];
        [feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
        NSString *message = warnings.count > 0 ? [warnings componentsJoinedByString:@"\n"] : @"数据已写回当前的应用容器。";
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复完成" message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentAlert:alert from:controller sourceView:nil];
    }];
}

+ (void)renameBackup:(ABBackupInfo *)backup fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"备份备注" message:@"用备注区分这份备份，例如主号或新号。留空就恢复成原来的名称。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = backup.customName;
        textField.placeholder = backup.displayName;
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        NSString *name = alert.textFields.firstObject.text ?: @"";
        if (![ABBackupEngine renameBackupAtURL:backup.fileURL name:name error:&error]) {
            UIAlertController *failure = [UIAlertController alertControllerWithTitle:@"没有改成" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [failure addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [self presentAlert:failure from:controller sourceView:nil];
            return;
        }
        if (completion) {
            completion();
        }
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentAlert:alert from:controller sourceView:nil];
}

+ (void)shareBackup:(ABBackupInfo *)backup fromViewController:(UIViewController *)controller sourceView:(UIView *)sourceView {
    if (!backup.fileURL) {
        return;
    }
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[backup.fileURL] applicationActivities:nil];
    UIPopoverPresentationController *popover = activity.popoverPresentationController;
    if (popover) {
        UIView *anchor = sourceView ?: controller.view;
        popover.sourceView = anchor;
        popover.sourceRect = anchor.bounds;
    }
    [controller presentViewController:activity animated:YES completion:nil];
}

+ (void)confirmDelete:(ABBackupInfo *)backup fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除备份" message:[NSString stringWithFormat:@"删除「%@」这份备份？应用里的数据不会变。", backup.preferredTitle] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [ABBackupEngine deleteBackupAtURL:backup.fileURL];
        if (completion) {
            completion();
        }
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentAlert:alert from:controller sourceView:nil];
}

+ (ABAppInfo *)installedShopeeApp:(ABShopeeMarket *)market {
    ABAppLibrary *library = [ABAppLibrary sharedLibrary];
    ABAppInfo *exact = [library appForBundleIdentifier:market.bundleIdentifier];
    if (exact) {
        return exact;
    }
    NSString *suffix = [@"." stringByAppendingString:market.bundleIdentifier.lastPathComponent.lowercaseString];
    for (ABAppInfo *app in [library installedApps]) {
        NSString *bundleIdentifier = app.bundleIdentifier.lowercaseString;
        if ([bundleIdentifier containsString:@"shopee"] && [bundleIdentifier hasSuffix:suffix] && ![bundleIdentifier hasSuffix:@".tw"]) {
            return app;
        }
    }
    return nil;
}

+ (ABBackupInfo *)preferredBackupForBundle:(NSString *)bundleIdentifier in:(NSArray<ABBackupInfo *> *)backups {
    ABBackupInfo *used = nil;
    ABBackupInfo *newest = nil;
    for (ABBackupInfo *backup in backups) {
        if (![backup.bundleIdentifier isEqualToString:bundleIdentifier]) {
            continue;
        }
        NSDate *created = backup.createdAt ?: [NSDate dateWithTimeIntervalSince1970:0];
        NSDate *newestCreated = newest.createdAt ?: [NSDate dateWithTimeIntervalSince1970:0];
        if (!newest || [created compare:newestCreated] == NSOrderedDescending) {
            newest = backup;
        }
        if (backup.lastUsedAt && (!used || [backup.lastUsedAt compare:used.lastUsedAt] == NSOrderedDescending)) {
            used = backup;
        }
    }
    return used ?: newest;
}

+ (NSArray<ABShopeeJob *> *)jobsForKind:(NSInteger)kind {
    [[ABAppLibrary sharedLibrary] reload];
    NSArray<ABBackupInfo *> *backups = kind == 1 ? [ABBackupEngine allBackupsWithUnreadableCount:nil error:nil] : nil;
    NSMutableArray<ABShopeeJob *> *jobs = [NSMutableArray array];
    for (ABShopeeMarket *market in [ABShopeeMarkets countries]) {
        ABShopeeJob *job = [ABShopeeJob new];
        job.name = market.name;
        ABAppInfo *app = [self installedShopeeApp:market];
        if (!app) {
            job.skipReason = @"未安装";
        } else if (kind == 1) {
            ABBackupInfo *backup = [self preferredBackupForBundle:app.bundleIdentifier in:backups];
            if (!backup) {
                backup = [self preferredBackupForBundle:market.bundleIdentifier in:backups];
            }
            if (!backup) {
                job.skipReason = @"没有备份";
            } else {
                job.backup = backup;
            }
        } else {
            job.app = app;
        }
        [jobs addObject:job];
    }
    return jobs;
}

+ (void)backupShopeeSevenFromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    [self runShopeeSevenKind:0 fromViewController:controller completion:completion];
}

+ (void)restoreShopeeSevenFromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<ABBackupInfo *> *backups = [ABBackupEngine allBackupsWithUnreadableCount:nil error:nil];
        NSMutableArray<ABBackupInfo *> *combined = [NSMutableArray array];
        NSString *currentPath = nil;
        NSDate *currentUsed = nil;
        for (ABBackupInfo *backup in backups) {
            if (!backup.combined) {
                continue;
            }
            [combined addObject:backup];
            if (backup.lastUsedAt && (!currentUsed || [backup.lastUsedAt compare:currentUsed] == NSOrderedDescending)) {
                currentUsed = backup.lastUsedAt;
                currentPath = backup.fileURL.path;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (combined.count == 0) {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有七国备份" message:@"还没有七国合集。请先点「一键备份七国」，再从列表里指定要还原的那一份。" preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [self presentAlert:alert from:controller sourceView:nil];
                if (completion) {
                    completion();
                }
                return;
            }
            UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"选择七国备份" message:@"只还原选中的这一份，不会和其他备份混在一起。" preferredStyle:UIAlertControllerStyleActionSheet];
            for (ABBackupInfo *backup in combined) {
                NSString *when = ABFormatDate(backup.createdAt);
                NSString *label = when.length > 0 ? [NSString stringWithFormat:@"%@ · %@", backup.preferredTitle, when] : backup.preferredTitle;
                if (currentPath.length > 0 && [backup.fileURL.path isEqualToString:currentPath]) {
                    label = [@"当前 · " stringByAppendingString:label];
                }
                [sheet addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                    [self restoreShopeeBundle:backup fromViewController:controller completion:completion];
                }]];
            }
            [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *action) {
                if (completion) {
                    completion();
                }
            }]];
            [self presentAlert:sheet from:controller sourceView:controller.view];
        });
    });
}

+ (void)restoreShopeeBundle:(ABBackupInfo *)backup fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    ABBackupEngine *engine = [ABBackupEngine new];
    ABProgressOverlay *overlay = [ABProgressOverlay showInView:[self hostViewForController:controller] title:@"正在读取七国备份" cancelHandler:^{
        [engine cancel];
    }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *manifest = nil;
        NSError *readError = nil;
        BOOL ok = [ABTarArchive summarizeArchiveAtURL:backup.fileURL manifest:&manifest uncompressedBytes:NULL error:&readError];
        NSArray *members = ok && [manifest[@"members"] isKindOfClass:[NSArray class]] ? manifest[@"members"] : nil;
        if (!ok || members.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [overlay dismiss];
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法还原" message:readError.localizedDescription ?: @"这份七国备份里没有国家数据" preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [self presentAlert:alert from:controller sourceView:nil];
                if (completion) {
                    completion();
                }
            });
            return;
        }
        NSURL *temp = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"ab-seven-%@", [NSUUID UUID].UUIDString]] isDirectory:YES];
        NSError *extractError = nil;
        BOOL extracted = [ABTarArchive extractArchiveAtURL:backup.fileURL toURL:temp onProgress:nil shouldStop:^BOOL{
            return engine.cancelled;
        } error:&extractError];
        if (extracted) {
            [[ABAppLibrary sharedLibrary] reload];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [overlay dismiss];
            if (!extracted) {
                [[NSFileManager defaultManager] removeItemAtURL:temp error:nil];
                if (!(extractError.code == ABErrorCancelled && [extractError.domain isEqualToString:ABErrorDomain])) {
                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法还原" message:extractError.localizedDescription ?: @"解压七国备份失败" preferredStyle:UIAlertControllerStyleAlert];
                    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                    [self presentAlert:alert from:controller sourceView:nil];
                }
                if (completion) {
                    completion();
                }
                return;
            }
            NSMutableArray<ABShopeeJob *> *jobs = [NSMutableArray array];
            for (NSDictionary *member in members) {
                if (![member isKindOfClass:[NSDictionary class]]) {
                    continue;
                }
                NSString *bundleID = [member[@"bundleIdentifier"] isKindOfClass:[NSString class]] ? member[@"bundleIdentifier"] : @"";
                NSString *name = [member[@"displayName"] isKindOfClass:[NSString class]] ? member[@"displayName"] : bundleID;
                NSString *file = [member[@"file"] isKindOfClass:[NSString class]] ? member[@"file"] : @"";
                ABShopeeJob *job = [ABShopeeJob new];
                job.name = name.length ? name : bundleID;
                NSURL *memberURL = temp;
                NSString *folder = file.stringByDeletingLastPathComponent;
                if (folder.length > 0 && ![folder isEqualToString:@"."]) {
                    memberURL = [memberURL URLByAppendingPathComponent:folder];
                }
                if (file.lastPathComponent.length > 0) {
                    memberURL = [memberURL URLByAppendingPathComponent:file.lastPathComponent];
                } else {
                    memberURL = nil;
                }
                if (bundleID.length == 0 || !memberURL || ![[NSFileManager defaultManager] fileExistsAtPath:memberURL.path]) {
                    job.skipReason = @"备份内容缺失";
                } else if (![[ABAppLibrary sharedLibrary] appForBundleIdentifier:bundleID]) {
                    job.skipReason = @"未安装";
                } else {
                    ABBackupInfo *inner = [ABBackupInfo new];
                    inner.fileURL = memberURL;
                    inner.bundleIdentifier = bundleID;
                    inner.displayName = job.name;
                    job.backup = inner;
                }
                [jobs addObject:job];
            }
            ABShopeeBatch *batch = [ABShopeeBatch new];
            batch.jobs = jobs;
            batch.controller = controller;
            batch.completion = ^{
                [[NSFileManager defaultManager] removeItemAtURL:temp error:nil];
                if (batch.doneNames.count > 0) {
                    [ABBackupEngine markBackupUsedAtURL:backup.fileURL];
                }
                if (completion) {
                    completion();
                }
            };
            batch.kind = 1;
            batch.actionTitle = @"还原";
            batch.doneNames = [NSMutableArray array];
            batch.notes = [NSMutableArray array];
            batch.engines = [NSMutableArray array];
            batch.activeNames = [NSMutableArray array];
            NSUInteger runnable = 0;
            for (ABShopeeJob *job in jobs) {
                if (job.skipReason.length > 0) {
                    [batch.notes addObject:[NSString stringWithFormat:@"%@：%@", job.name, job.skipReason]];
                } else {
                    runnable++;
                }
            }
            if (runnable == 0) {
                [self finishShopeeBatch:batch];
                return;
            }
            batch.overlay = [ABProgressOverlay showInView:[self hostViewForController:controller] title:[NSString stringWithFormat:@"正在还原「%@」", backup.preferredTitle] cancelHandler:^{
                batch.cancelled = YES;
                for (ABBackupEngine *running in batch.engines) {
                    [running cancel];
                }
            }];
            [batch.overlay setShowsOnlyProgress:YES];
            [self pumpShopeeBatch:batch];
        });
    });
}

+ (void)cleanShopeeSevenFromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    [self runShopeeSevenKind:2 fromViewController:controller completion:completion];
}

+ (NSString *)titleForKind:(NSInteger)kind {
    if (kind == 1) {
        return @"还原";
    }
    if (kind == 2) {
        return @"清理";
    }
    return @"备份";
}

+ (void)runShopeeSevenKind:(NSInteger)kind fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<ABShopeeJob *> *jobs = [self jobsForKind:kind];
        dispatch_async(dispatch_get_main_queue(), ^{
            ABShopeeBatch *batch = [ABShopeeBatch new];
            batch.jobs = jobs;
            batch.controller = controller;
            batch.completion = completion;
            batch.kind = kind;
            batch.actionTitle = [self titleForKind:kind];
            batch.doneNames = [NSMutableArray array];
            batch.notes = [NSMutableArray array];
            batch.engines = [NSMutableArray array];
            batch.activeNames = [NSMutableArray array];
            NSUInteger runnable = 0;
            for (ABShopeeJob *job in jobs) {
                if (job.skipReason.length > 0) {
                    [batch.notes addObject:[NSString stringWithFormat:@"%@：%@", job.name, job.skipReason]];
                } else {
                    runnable++;
                }
            }
            if (runnable == 0) {
                [self finishShopeeBatch:batch];
                return;
            }
            NSString *overlayTitle = kind == 1 ? @"正在还原虾皮七国" : (kind == 2 ? @"正在清理虾皮七国" : @"正在备份虾皮七国");
            batch.overlay = [ABProgressOverlay showInView:[self hostViewForController:controller] title:overlayTitle cancelHandler:^{
                batch.cancelled = YES;
                for (ABBackupEngine *engine in batch.engines) {
                    [engine cancel];
                }
            }];
            if (kind == 0) {
                NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"ab-seven-build-%@", [NSUUID UUID].UUIDString]];
                batch.tempDirectory = [NSURL fileURLWithPath:path isDirectory:YES];
                NSError *directoryError = nil;
                if (![[NSFileManager defaultManager] createDirectoryAtURL:batch.tempDirectory withIntermediateDirectories:YES attributes:nil error:&directoryError]) {
                    [batch.overlay dismiss];
                    batch.overlay = nil;
                    [batch.notes addObject:directoryError.localizedDescription ?: @"无法创建临时目录，已取消，避免生成 7 个分散备份"];
                    [self finishShopeeBatch:batch];
                    return;
                }
            }
            if (kind == 1) {
                [batch.overlay setShowsOnlyProgress:YES];
            }
            [self pumpShopeeBatch:batch];
        });
    });
}

+ (NSArray<ABShopeeJob *> *)runnableJobs:(ABShopeeBatch *)batch {
    NSMutableArray<ABShopeeJob *> *jobs = [NSMutableArray array];
    for (ABShopeeJob *job in batch.jobs) {
        if (job.skipReason.length == 0) {
            [jobs addObject:job];
        }
    }
    return jobs;
}

+ (void)refreshShopeeBatch:(ABShopeeBatch *)batch {
    NSUInteger total = [self runnableJobs:batch].count;
    double fraction = total == 0 ? 0 : (double)batch.doneNames.count / (double)total;
    NSString *names = batch.activeNames.count > 0 ? [batch.activeNames componentsJoinedByString:@"、"] : batch.actionTitle;
    NSString *message = batch.inflight > 1 ? [NSString stringWithFormat:@"%@（同时 %lu 个）", names, (unsigned long)batch.inflight] : names;
    [batch.overlay updateCountMessage:message fraction:fraction done:batch.doneNames.count total:MAX(total, 1)];
}

+ (void)pumpShopeeBatch:(ABShopeeBatch *)batch {
    if (batch.didFinish) {
        return;
    }
    NSArray<ABShopeeJob *> *runnable = [self runnableJobs:batch];
    while (!batch.cancelled && batch.inflight < 3 && batch.index < runnable.count) {
        ABShopeeJob *job = runnable[batch.index];
        batch.index += 1;
        batch.inflight += 1;
        [batch.activeNames addObject:job.name];
        ABBackupEngine *engine = [ABBackupEngine new];
        [batch.engines addObject:engine];
        ABShopeeBatch *held = batch;
        void (^next)(NSError *) = ^(NSError *error) {
            if (held.inflight > 0) {
                held.inflight -= 1;
            }
            [held.activeNames removeObject:job.name];
            if (error.code == ABErrorCancelled && [error.domain isEqualToString:ABErrorDomain]) {
                held.cancelled = YES;
            } else if (error) {
                [held.notes addObject:[NSString stringWithFormat:@"%@：%@", job.name, error.localizedDescription ?: @"没有完成"]];
            } else {
                [held.doneNames addObject:job.name];
            }
            [self pumpShopeeBatch:held];
        };
        if (batch.kind == 1) {
            [engine restoreBackupAtURL:job.backup.fileURL bundleIdentifier:job.backup.bundleIdentifier progress:^(__unused NSString *message, __unused double fraction, __unused uint64_t bytesDone, __unused uint64_t bytesTotal) {
                [self refreshShopeeBatch:held];
            } completion:^(NSArray<NSString *> *warnings, NSError *error) {
                if (warnings.count > 0 && !error) {
                    [held.notes addObject:[NSString stringWithFormat:@"%@：%@", job.name, [warnings componentsJoinedByString:@" "]]];
                }
                next(error);
            }];
        } else if (batch.kind == 2) {
            [engine cleanApp:job.app progress:^(__unused NSString *message, __unused double fraction, __unused uint64_t bytesDone, __unused uint64_t bytesTotal) {
                [self refreshShopeeBatch:held];
            } completion:^(NSError *error) {
                next(error);
            }];
        } else {
            [engine backupApp:job.app options:[ABBackupOptions currentOptions] toDirectory:held.tempDirectory progress:^(__unused NSString *message, __unused double fraction, __unused uint64_t bytesDone, __unused uint64_t bytesTotal) {
                [self refreshShopeeBatch:held];
            } completion:^(NSURL *archiveURL, NSError *error) {
                if (!error) {
                    job.outputURL = archiveURL;
                }
                next(error);
            }];
        }
    }
    [self refreshShopeeBatch:batch];
    if (batch.inflight == 0 && (batch.cancelled || batch.index >= runnable.count)) {
        if (batch.kind == 0 && !batch.packing) {
            batch.packing = YES;
            if (batch.cancelled) {
                [batch.notes addObject:@"已停止，没备份完的国家不会放进这一份"];
            }
            [self packShopeeBatch:batch];
            return;
        }
        if (batch.cancelled) {
            [batch.notes addObject:@"已停止，还没开始的国家没有继续"];
        }
        [self finishShopeeBatch:batch];
    }
}

+ (void)packShopeeBatch:(ABShopeeBatch *)batch {
    NSMutableArray<NSDictionary *> *members = [NSMutableArray array];
    for (ABShopeeJob *job in batch.jobs) {
        if (!job.outputURL || job.app.bundleIdentifier.length == 0) {
            continue;
        }
        [members addObject:@{
            @"url": job.outputURL,
            @"bundleIdentifier": job.app.bundleIdentifier,
            @"displayName": job.name ?: job.app.bundleIdentifier
        }];
    }
    [batch.overlay updateCountMessage:@"正在合成一份七国备份" fraction:1 done:batch.doneNames.count total:MAX([self runnableJobs:batch].count, 1)];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSURL *archive = members.count > 0 ? [ABBackupEngine writeShopeeBundleWithMembers:members error:&error] : nil;
        BOOL keptSeparate = NO;
        if (!archive && members.count > 0) {
            NSURL *backups = [ABBackupEngine backupDirectoryURL:nil];
            NSFileManager *files = [NSFileManager defaultManager];
            for (NSDictionary *member in members) {
                NSURL *source = member[@"url"];
                if (!backups || ![source isKindOfClass:[NSURL class]] || ![files fileExistsAtPath:source.path]) {
                    continue;
                }
                NSString *base = source.lastPathComponent.stringByDeletingPathExtension;
                NSURL *target = [backups URLByAppendingPathComponent:[base stringByAppendingPathExtension:@"abackup"]];
                NSInteger suffix = 2;
                while ([files fileExistsAtPath:target.path]) {
                    target = [backups URLByAppendingPathComponent:[[NSString stringWithFormat:@"%@-%ld", base, (long)suffix] stringByAppendingPathExtension:@"abackup"]];
                    suffix++;
                }
                if ([files copyItemAtURL:source toURL:target error:nil]) {
                    keptSeparate = YES;
                }
            }
        }
        if (batch.tempDirectory) {
            [[NSFileManager defaultManager] removeItemAtURL:batch.tempDirectory error:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (archive) {
                [batch.notes insertObject:@"已合成一份七国备份。列表里只显示这一份，点它即可还原，也可以改备注。" atIndex:0];
            } else if (members.count > 0) {
                [batch.notes addObject:keptSeparate ? [NSString stringWithFormat:@"合成失败，已改成单独保留。%@", error.localizedDescription ?: @""] : (error.localizedDescription ?: @"合成七国备份失败")];
            } else {
                [batch.notes addObject:@"没有生成七国备份"];
            }
            [self finishShopeeBatch:batch];
        });
    });
}

+ (void)finishShopeeBatch:(ABShopeeBatch *)batch {
    if (batch.didFinish) {
        return;
    }
    batch.didFinish = YES;
    [batch.overlay dismiss];
    batch.overlay = nil;
    if (batch.completion) {
        batch.completion();
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (batch.doneNames.count > 0) {
        [parts addObject:[NSString stringWithFormat:@"已%@：%@", batch.actionTitle, [batch.doneNames componentsJoinedByString:@"、"]]];
    } else {
        [parts addObject:[NSString stringWithFormat:@"没有%@任何虾皮", batch.actionTitle]];
    }
    if (batch.notes.count > 0) {
        [parts addObject:[batch.notes componentsJoinedByString:@"\n"]];
    }
    BOOL stopped = batch.cancelled;
    BOOL failed = batch.doneNames.count == 0;
    NSString *title = stopped ? @"已停止" : (failed ? [NSString stringWithFormat:@"没有%@", batch.actionTitle] : [NSString stringWithFormat:@"%@完成", batch.actionTitle]);
    if (!stopped && !failed) {
        UINotificationFeedbackGenerator *feedback = [UINotificationFeedbackGenerator new];
        [feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:[parts componentsJoinedByString:@"\n\n"] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *controller = batch.controller;
    if (controller) {
        [self presentAlert:alert from:controller sourceView:nil];
    }
}

@end
