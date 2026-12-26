#define EMBER_TEST_SHARED_GPU
#include "engine.mm"
#include <iostream>
static void run(int op,string msg="",int i=0){
    ember_action(op,i,(const uint8_t*)msg.data(),msg.size());
    auto start=llama_time_us();
    while(busy){
        if(llama_time_us()-start>60000000)cancelJob=true;
        usleep(10000);
    }
    if(!errorText.empty())throw runtime_error(errorText);
}
int main(int argc,char **argv){@autoreleasepool{
    run(0,argv[1]);
    int i=0;while(i<files.size() && files[i]!=argv[2])++i;
    run(2,"",i);
    run(7,"Which model are you? Answer in one sentence.");cerr<<"Identity: "<<reply<<endl;run(4);
    cout<<"turn,prior,new_frame,prefill,used,max,ttft_us,decode_tps,reply"<<endl;
    int prev=0;
    for(int j=1;j<=10;j++){
        string msg=j==1?"Remember the word kumquat. Reply only OK.":j==10?"What word did I ask you to remember? Reply with just that word.":"Reply with just the number "+to_string(j)+".";
        int expect=frame(msg,j==1).size();
        run(7,msg);
        cout<<j<<","<<data_[Prior]<<","<<expect<<","<<data_[Prefill]<<","<<data_[Used]<<","<<data_[Capacity]<<","<<data_[TTFT]<<","<<data_[Rate]/10.0<<","<<reply<<endl;
        assert(prev==data_[Prior] && expect==data_[Prefill] && data_[TTFT]>0 && used()==prev+expect+data_[Generated]+1);
        prev=used();
    }
    assert(reply.find("umquat")!=string::npos);
    snapshot=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    saveChat();
    assert([NSArray arrayWithContentsOfFile:snapshot].count==10);
    run(3);assert(!ctx);run(2,"",i);
    run(7,"Repeat the remembered word only.");
    assert(data_[Prior]==0 && data_[Prefill]>prev/2 && reply.find("umquat")!=string::npos);
    run(4);assert(!used() && ![NSFileManager.defaultManager fileExistsAtPath:snapshot]);
    string msg="Write a long essay about clouds.";
    ember_action(7,0,(const uint8_t*)msg.data(),msg.size());
    while(busy && ember_num(9)<2)usleep(10000);
    run(5);assert(data_[Stopped]);run(3);assert(!ctx);run(9);
    cerr<<"Reload, reset, stop and unload passed"<<endl;
}}
