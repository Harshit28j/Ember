#include "engine.mm"
#include <iostream>
int main(int argc,char **argv){@autoreleasepool{
    snapshot=@(argv[2]);
    for(NSArray *r in [NSArray arrayWithContentsOfFile:snapshot])
        history.emplace_back([r[0] UTF8String],[r[1] UTF8String]);
    llama_backend_init();files.push_back(argv[1]);loadModel(0);
    bool cold=string(argv[3])=="save";
    int before=used();
    assert(cold?before==0:before>0 && cacheStatus==2);
    string q=cold?"Remember the word kumquat. Reply only OK.":"What word did I ask you to remember? Answer with only the word.";
    int expected=frame(q,cold).size();
    generate(q);
    cout<<"restored="<<before<<" expected="<<expected<<" prefilled="<<data_[Prefill]<<" used="<<used()<<" saved="<<cacheStatus<<" answer="<<reply<<endl;
    assert(data_[Prefill]==expected && cacheStatus==1);
    if(!cold){assert(reply.find("umquat")!=string::npos);ember_action(4,0,nullptr,0);assert(!used() && !digest(cachePath()));}
    unload();
}}
