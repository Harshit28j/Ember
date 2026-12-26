#import <Metal/Metal.h>
#import <mach/mach.h>
static NSURL *queuedURL;
static NSString *details=@"";
@interface EmberDrop : NSView <NSDraggingDestination>
@end
@implementation EmberDrop
-(NSView*)hitTest:(NSPoint)p{return nil;}
-(NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender{return NSDragOperationCopy;}
-(BOOL)performDragOperation:(id<NSDraggingInfo>)sender{
    NSURL *u=[sender.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}].firstObject;
    if(u)queuedURL=u;
    return u!=nil;
}
-(void)openFiles:(NSAppleEventDescriptor*)event reply:(NSAppleEventDescriptor*)response{
    NSURL *url=[[[event paramDescriptorForKeyword:keyDirectObject] descriptorAtIndex:1] fileURLValue];
    if(url.isFileURL)queuedURL=url;
}
@end
static EmberDrop *drop;
static void registerDrop(){
    drop=[EmberDrop new];
    [drop registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    [NSAppleEventManager.sharedAppleEventManager setEventHandler:drop andSelector:@selector(openFiles:reply:) forEventClass:kCoreEventClass andEventID:kAEOpenDocuments];
}
static void attachDrop(){
    NSView *v=NSApp.mainWindow.contentView;
    if(v && !drop.superview && drop){
        drop.frame=v.bounds;
        drop.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        [v addSubview:drop];
    }
}
static uint64_t available(){
    mach_msg_type_number_t n=HOST_VM_INFO64_COUNT;vm_statistics64_data_t vm{};
    if(host_statistics64(mach_host_self(),HOST_VM_INFO64,(host_info64_t)&vm,&n)!=KERN_SUCCESS)return 0;
    return ((uint64_t)vm.free_count+vm.inactive_count)*vm_page_size;
}
static NSString *sizeLabel(uint64_t size){
    return [NSByteCountFormatter stringFromByteCount:size countStyle:NSByteCountFormatterCountStyleMemory];
}
static string report(){
    task_vm_info_data_t vm{};mach_msg_type_number_t n=TASK_VM_INFO_COUNT;
    task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&vm,&n);
    id<MTLDevice> gpu=MTLCreateSystemDefaultDevice();
    uint64_t ram=NSProcessInfo.processInfo.physicalMemory;
    NSString *suggest=ram>=24000000000ULL?@"Try Qwen2.5 7B Instruct Q4_K_M":@"Try Qwen2.5 1.5B Instruct Q4_K_M";
    return [NSString stringWithFormat:@"%@\nMac memory %@   ·   Free + inactive %@\nEmber footprint %@   ·   Metal allocated %@\n%@   ·   %@",details,sizeLabel(ram),sizeLabel(available()),sizeLabel(vm.phys_footprint),sizeLabel(gpu.currentAllocatedSize),gpu.name?:@"CPU",suggest].UTF8String;
}
static NSArray<NSString*> *archivePaths=@[];
static vector<string> titles;
static void readRows(){
    history.clear();
    for(NSArray *r in [NSArray arrayWithContentsOfFile:snapshot])
        if([r isKindOfClass:NSArray.class] && r.count==2 && [r[0] isKindOfClass:NSString.class] && [r[1] isKindOfClass:NSString.class])
            history.emplace_back([r[0] UTF8String],[r[1] UTF8String]);
}
static void listChats(){
    titles.clear();NSMutableArray *paths=[NSMutableArray array];
    NSString *dir=snapshot.stringByDeletingLastPathComponent;
    for(NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil] sortedArrayUsingSelector:@selector(compare:)]){
        if(![name hasPrefix:@"chat-"] || ![name hasSuffix:@".plist"])continue;
        NSString *path=[dir stringByAppendingPathComponent:name];
        NSArray *rows=[NSArray arrayWithContentsOfFile:path];
        if(!rows.count)continue;
        NSMutableString *summary=[NSMutableString string];
        for(NSArray *row in rows)if([row isKindOfClass:NSArray.class] && row.count==2)[summary appendFormat:@"%@ %@ ",row[0],row[1]];
        titles.emplace_back(summary.UTF8String);[paths addObject:path];
    }
    archivePaths=paths;
}
static void archiveCurrent(){
    if(!snapshot || history.empty())return;
    NSString *base=[snapshot.stringByDeletingLastPathComponent stringByAppendingPathComponent:[NSString stringWithFormat:@"chat-%@.plist",NSUUID.UUID.UUIDString]];
    for(NSString *ext in @[@"",@".kv",@".meta"]){
        NSString *src=[snapshot stringByAppendingString:ext];
        if([NSFileManager.defaultManager fileExistsAtPath:src])
            [NSFileManager.defaultManager moveItemAtPath:src toPath:[base stringByAppendingString:ext] error:nil];
    }
}
static void resetSession(){
    if(ctx)llama_memory_clear(llama_get_memory(ctx),true);
    cacheStatus=0;
    for(int i=Prior;i<=Stopped;i++)if(i!=Capacity)data_[i]=0;
    data_[PromptUs]=data_[ThinkingUs]=0;
}
static void switchChat(int i){
    if(i<0 || i>=archivePaths.count)return;
    NSString *target=archivePaths[i];archiveCurrent();resetSession();
    for(NSString *ext in @[@"",@".kv",@".meta"])
        [NSFileManager.defaultManager moveItemAtPath:[target stringByAppendingString:ext] toPath:[snapshot stringByAppendingString:ext] error:nil];
    readRows();if(ctx){restoreKV();data_[Used]=used();}
}
