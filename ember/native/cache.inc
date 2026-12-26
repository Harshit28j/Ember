// Only the latest single conversation is resumable. A missing or stale pair
// falls back to the saved text on the first send.
#import <CommonCrypto/CommonDigest.h>
static atomic<int> cacheStatus;
static NSString *cachePath(){return [snapshot stringByAppendingString:@".kv"];}
static NSString *manifest(){return [snapshot stringByAppendingString:@".meta"];}
static void discardCache(){
    cacheStatus=0;
    if(snapshot)for(NSString *p in @[manifest(),cachePath()])
        [NSFileManager.defaultManager removeItemAtPath:p error:nil];
}
static NSData *digest(NSString *path){
    NSData *d=[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if(!d || d.length>UINT32_MAX)return nil;
    uint8_t sum[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes,(CC_LONG)d.length,sum);
    return [NSData dataWithBytes:sum length:sizeof(sum)];
}
static NSDictionary *signature(){
    NSString *path=@(files.at(loaded).c_str());
    NSDictionary *a=[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    NSData *chat=digest(snapshot);
    if(!a || !chat)return nil;
    return @{@"model":path,@"size":@(a.fileSize),@"inode":@(a.fileSystemFileNumber),
             @"date":a.fileModificationDate,@"context":@(llama_n_ctx(ctx)),
             @"format":@"ember-muse-plain-1", @"chat":chat};
}
static void saveKV(){
    if(!snapshot || !ctx || !used())return;
    cacheStatus=-1;
    NSDictionary *key=signature();
    if(!key)return;
    NSString *temp=[cachePath() stringByAppendingString:NSUUID.UUID.UUIDString];
    size_t n=llama_state_seq_save_file(ctx,temp.fileSystemRepresentation,0,nullptr,0);
    if(!n || rename(temp.fileSystemRepresentation,cachePath().fileSystemRepresentation)){
        [NSFileManager.defaultManager removeItemAtPath:temp error:nil];return;
    }
    NSData *sum=digest(cachePath());
    if(!sum)return;
    NSDictionary *meta=@{@"key":key,@"hash":sum,@"positions":@(used())};
    NSData *bytes=[NSPropertyListSerialization dataWithPropertyList:meta format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if([bytes writeToFile:manifest() atomically:YES])cacheStatus=1;
}
static void restoreKV(){
    cacheStatus=0;
    if(!snapshot || history.empty())return;
    NSDictionary *meta=[NSDictionary dictionaryWithContentsOfFile:manifest()];
    if(!meta || ![signature() isEqual:meta[@"key"]] || ![digest(cachePath()) isEqual:meta[@"hash"]])return;
    llama_token dummy=0;size_t count=0;
    if(llama_state_seq_load_file(ctx,cachePath().fileSystemRepresentation,0,&dummy,1,&count)
       && used()>0 && used()==[meta[@"positions"] intValue])cacheStatus=2;
    else llama_memory_clear(llama_get_memory(ctx),true);
}
