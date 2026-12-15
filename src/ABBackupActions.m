#import "ABBackupActions.h"
#import "ABAppLibrary.h"
#import "ABBackupEngine.h"
#import "ABProgressOverlay.h"
#import "ABShopeeMarkets.h"

@interface ABShopeeJob : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong, nullable) ABAppInfo *app;
@property (nonatomic, strong, nullable) ABBackupInfo *backup;
@property (nonatomic, copy, nullable) NSString *skipReason;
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
@property (nonatomic) BOOL restoring;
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
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"修改备份名" message:@"用这个名字标记用途。留空就恢复成应用原名。上次使用时间会在恢复成功后自动记录。" preferredStyle:UIAlertControllerStyleAlert];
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

+ (NSArray<ABShopeeJob *> *)jobsForRestore:(BOOL)restore {
    [[ABAppLibrary sharedLibrary] reload];
    NSArray<ABBackupInfo *> *backups = restore ? [ABBackupEngine allBackupsWithUnreadableCount:nil error:nil] : nil;
    NSMutableArray<ABShopeeJob *> *jobs = [NSMutableArray array];
    for (ABShopeeMarket *market in [ABShopeeMarkets countries]) {
        ABShopeeJob *job = [ABShopeeJob new];
        job.name = market.name;
        ABAppInfo *app = [self installedShopeeApp:market];
        if (!app) {
            job.skipReason = @"未安装";
        } else if (restore) {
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
    [self runShopeeSevenRestoring:NO fromViewController:controller completion:completion];
}

+ (void)restoreShopeeSevenFromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    [self runShopeeSevenRestoring:YES fromViewController:controller completion:completion];
}

+ (void)runShopeeSevenRestoring:(BOOL)restoring fromViewController:(UIViewController *)controller completion:(dispatch_block_t)completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<ABShopeeJob *> *jobs = [self jobsForRestore:restoring];
        dispatch_async(dispatch_get_main_queue(), ^{
            ABShopeeBatch *batch = [ABShopeeBatch new];
            batch.jobs = jobs;
            batch.controller = controller;
            batch.completion = completion;
            batch.restoring = restoring;
            batch.actionTitle = restoring ? @"还原" : @"备份";
            batch.doneNames = [NSMutableArray array];
            batch.notes = [NSMutableArray array];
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
            ABBackupEngine *engine = [ABBackupEngine sharedEngine];
            batch.overlay = [ABProgressOverlay showInView:[self hostViewForController:controller] title:restoring ? @"正在还原虾皮七国" : @"正在备份虾皮七国" cancelHandler:^{
                batch.cancelled = YES;
                [engine cancel];
            }];
            if (restoring) {
                [batch.overlay setShowsOnlyProgress:YES];
            }
            [self advanceShopeeBatch:batch];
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

+ (void)advanceShopeeBatch:(ABShopeeBatch *)batch {
    if (batch.cancelled) {
        [batch.notes addObject:@"已停止，后面的国家没有继续"];
        [self finishShopeeBatch:batch];
        return;
    }
    NSArray<ABShopeeJob *> *runnable = [self runnableJobs:batch];
    if (batch.index >= runnable.count) {
        [self finishShopeeBatch:batch];
        return;
    }
    ABShopeeJob *job = runnable[batch.index];
    NSUInteger position = batch.index + 1;
    NSUInteger total = runnable.count;
    ABBackupEngine *engine = [ABBackupEngine sharedEngine];
    ABProgressBlock progress = ^(NSString *message, double fraction, uint64_t bytesDone, uint64_t bytesTotal) {
        (void)message;
        double overall = total == 0 ? 0 : ((double)batch.index + MIN(MAX(fraction, 0), 1)) / (double)total;
        [batch.overlay updateMessage:[NSString stringWithFormat:@"%@ %lu/%lu", job.name, (unsigned long)position, (unsigned long)total] fraction:overall bytesDone:bytesDone bytesTotal:bytesTotal];
    };
    ABShopeeBatch *held = batch;
    void (^next)(NSError *) = ^(NSError *error) {
        if (error.code == ABErrorCancelled && [error.domain isEqualToString:ABErrorDomain]) {
            held.cancelled = YES;
            [self advanceShopeeBatch:held];
            return;
        }
        if (error) {
            [held.notes addObject:[NSString stringWithFormat:@"%@：%@", job.name, error.localizedDescription ?: @"没有完成"]];
        } else {
            [held.doneNames addObject:job.name];
        }
        held.index += 1;
        [self advanceShopeeBatch:held];
    };
    if (batch.restoring) {
        [engine restoreBackupAtURL:job.backup.fileURL bundleIdentifier:job.backup.bundleIdentifier progress:progress completion:^(NSArray<NSString *> *warnings, NSError *error) {
            if (!error) {
                [ABBackupEngine markBackupUsedAtURL:job.backup.fileURL];
            }
            if (warnings.count > 0 && !error) {
                [held.notes addObject:[NSString stringWithFormat:@"%@：%@", job.name, [warnings componentsJoinedByString:@" "]]];
            }
            next(error);
        }];
        return;
    }
    [engine backupApp:job.app options:[ABBackupOptions currentOptions] progress:progress completion:^(NSURL *archiveURL, NSError *error) {
        (void)archiveURL;
        next(error);
    }];
}

+ (void)finishShopeeBatch:(ABShopeeBatch *)batch {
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
