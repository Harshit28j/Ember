#include "engine.mm"
#include <iostream>
int main(int argc,char**argv){@autoreleasepool{
    llama_backend_init();
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    snapshot=[dir stringByAppendingPathComponent:@"current.plist"];
    for(int j=1;j<argc;j++){
        files={argv[j]};loadModel(0);
        cout<<details.UTF8String<<endl;
        int prior=0;
        for(int t=0;t<10;t++){
            string q=t?"Respond only OK.":"Say OK.";
            int expected=frame(q,!t).size();
            generate(q);
            cout<<t+1<<","<<prior<<","<<expected<<","<<data_[Prefill]<<","<<used()<<","<<data_[TTFT]<<","<<reply.size()<<endl;
            assert(data_[Prior]==prior && data_[Prefill]==expected && !reply.empty());
            prior=used();
        }
        ember_action(10,0,nullptr,0);listChats();assert(!used() && titles.size()==1);
        switchChat(0);assert(used()==prior && history.size()==10);
        ember_action(4,0,nullptr,0);unload();
    }
}}
