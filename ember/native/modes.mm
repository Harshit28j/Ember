#include "engine.mm"
#include <iostream>
int main(int argc,char**argv){@autoreleasepool{
 llama_backend_init();files.push_back(argv[1]);loadModel(0);assert(muse());
 for(int m:{0,0,1,2,0}){
   int prev=used();string q=prev?"Reply only OK.":"hi";
   generate(q,m);
   cout<<m<<" prior="<<prev<<" prefill="<<data_[Prefill]<<" prompt_us="<<data_[PromptUs]<<" thinking_us="<<data_[ThinkingUs]<<" visible_us="<<data_[TTFT]<<" used="<<used()<<" bytes="<<reply.size()<<endl;
   assert(prev==data_[Prior] && frame(q,!prev,m).size()==data_[Prefill] && !reply.empty() && data_[PromptUs]>0);
   if(!m)assert(!data_[ThinkingUs]);
 }
 unload();
}}
