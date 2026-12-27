#import <AppKit/AppKit.h>
#include <llama.h>
#include <atomic>
#include <thread>
#include <mutex>
#include <vector>
#include <string>
#include <stdexcept>
using namespace std;
using Tokens=vector<llama_token>;
static llama_model *model;
static llama_context *ctx;
static const llama_vocab *vocab;
static thread worker;
static mutex guard;
static atomic<bool> busy, cancelJob;
static string reply, errorText, folder;
static vector<string> files, labels;
static vector<pair<string,string>> history;
static NSString *snapshot;
static bool saveChat(){
    if(!snapshot)return false;
    if(history.empty()){[NSFileManager.defaultManager removeItemAtPath:snapshot error:nil];return false;}
    NSMutableArray *rows=[NSMutableArray array];
    for(auto &[q,a]:history){
        NSString *question=@(q.c_str()), *answer=@(a.c_str());
        if(!question||!answer)return false;
        [rows addObject:@[question,answer]];
    }
    return [rows writeToFile:snapshot atomically:YES];
}
static void restoreChat(){
    if(![NSBundle.mainBundle.bundleIdentifier isEqual:@"local.blood.ember"])return;
    NSString *dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Ember"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
    snapshot=[dir stringByAppendingPathComponent:@"current.plist"];
    for(id row in [NSArray arrayWithContentsOfFile:snapshot]){
        if([row isKindOfClass:NSArray.class] && [row count]==2 && [row[0] isKindOfClass:NSString.class] && [row[1] isKindOfClass:NSString.class])
            history.emplace_back([row[0] UTF8String],[row[1] UTF8String]);
    }
}
static int loaded=-1;
enum {Busy, Loaded, Count, Prior, Prefill, Used, Capacity, TTFT, Rate, Generated, Stopped};
enum {PromptUs=13, ThinkingUs, IsMuse};
static int64_t data_[16];
static int used(){return llama_memory_seq_pos_max(llama_get_memory(ctx),0)+1;}
#include "cache.inc"
#include "desktop.inc"
static void unload(){
    details=@"";cacheStatus=0;
    if(ctx) llama_free(ctx);
    if(model) llama_model_free(model);
    ctx=nullptr; model=nullptr; loaded=-1;
    lock_guard<mutex> l(guard);
    fill(data_,data_+16,0);
}
static atomic<int> progressPct;
static bool progress(float f,void*){progressPct=(int)(f*100);return !cancelJob;}
static bool muse();
static int selected=-1;
static void checkFile(NSString *path){
    if(![path.pathExtension.lowercaseString isEqual:@"gguf"])
        throw runtime_error("Choose a chat model ending in .gguf. Safetensors and MLX folders cannot run here.");
    NSString *name=path.lastPathComponent.lowercaseString;
    if([name containsString:@"mmproj"] || [name containsString:@"adapter_model"])
        throw runtime_error("This is a companion file. Choose the main chat GGUF.");
    NSFileHandle *file=[NSFileHandle fileHandleForReadingAtPath:path];
    NSData *header=[file readDataOfLength:4];
    [file closeFile];
    if(header.length!=4 || memcmp(header.bytes,"GGUF",4))
        throw runtime_error("Invalid GGUF header. Check for an incomplete download or Git LFS pointer.");
    NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:@"-([0-9]{5})-of-([0-9]{5})[.]gguf$" options:0 error:nil];
    auto m=[re firstMatchInString:name options:0 range:NSMakeRange(0,name.length)];
    if(m){
        if([[name substringWithRange:[m rangeAtIndex:1]] intValue]!=1)
            throw runtime_error("Select shard 00001 with all parts in the same folder.");
        int total=[[name substringWithRange:[m rangeAtIndex:2]] intValue];
        for(int i=2;i<=total;i++){
            NSString *part=[path.lastPathComponent stringByReplacingCharactersInRange:[m rangeAtIndex:1] withString:[NSString stringWithFormat:@"%05d",i]];
            if(![NSFileManager.defaultManager fileExistsAtPath:[path.stringByDeletingLastPathComponent stringByAppendingPathComponent:part]])
                throw runtime_error("Missing GGUF shard. Download every part to the same folder.");
        }
    }
}
static void checkModel(const string &path){
    checkFile(@(path.c_str()));
    auto params=llama_model_default_params();params.vocab_only=true;params.n_gpu_layers=0;
    unique_ptr<llama_model,decltype(&llama_model_free)> probe(llama_model_load_from_file(path.c_str(),params),llama_model_free);
    if(!probe)throw runtime_error("Cannot read this model. Check its architecture and download.");
    if(!llama_model_has_decoder(probe.get()) || llama_model_has_encoder(probe.get()))
        throw runtime_error("Choose a decoder-only chat model. Encoder models are unsupported.");
    auto t=llama_model_chat_template(probe.get(),nullptr);
    if(!t)throw runtime_error("No chat template found. Choose a Chat or Instruct GGUF.");
    if(strstr(t,"assistant to=self") && strstr(t,"Reasoning strength"))return;
    llama_chat_message msg={"user","EMBER_INPUT_811"};char buf[65536];
    int n=llama_chat_apply_template(t,&msg,1,true,buf,sizeof(buf));
    if(n<=0 || n>=sizeof(buf) || string(buf,n).find(msg.content)==string::npos)
        throw runtime_error("This GGUF's chat template is unsupported by the bundled llama.cpp.");
}
static void loadModel(int i){
    checkModel(files.at(i));
    auto bytes=[NSFileManager.defaultManager attributesOfItemAtPath:@(files.at(i).c_str()) error:nil].fileSize;
    auto freeBytes=available();
    if(freeBytes && bytes>freeBytes && loaded<0){
        lock_guard<mutex> l(guard);errorText="Limited free memory. If the Mac slows down, unload this model.";
    }
    if(bytes>=NSProcessInfo.processInfo.physicalMemory)
        throw runtime_error("File exceeds physical memory. Try a smaller Q4_K_M chat model.");
    unload();
    auto p=llama_model_default_params();
#ifdef EMBER_TEST_SHARED_GPU
    p.n_gpu_layers=22;
#endif
    p.progress_callback=progress;
    model=llama_model_load_from_file(files.at(i).c_str(),p);
    if(!model) throw runtime_error("Could not load this GGUF.");
    auto cp=llama_context_default_params();
    cp.n_ctx=min(8192,llama_model_n_ctx_train(model)); cp.n_batch=512; cp.no_perf=false;
    ctx=llama_init_from_model(model,cp);
    if(!ctx){unload(); throw runtime_error("Unable to allocate context.");}
    vocab=llama_model_get_vocab(model);
    char desc[512]={},arch[128]={};
    llama_model_desc(model,desc,sizeof(desc));
    llama_model_meta_val_str(model,"general.architecture",arch,sizeof(arch));
    details=[NSString stringWithFormat:@"%s  ·  %s  ·  %.2fB parameters",arch,desc,llama_model_n_params(model)/1e9];
    loaded=i;restoreKV();
    lock_guard<mutex> l(guard);
    data_[Used]=used(); data_[IsMuse]=muse();data_[Loaded]=i+1; data_[Capacity]=llama_n_ctx(ctx);
}
static Tokens encode(const string &s,bool first,bool special=true){
    Tokens t(s.size()+32);
    int n=llama_tokenize(vocab,s.data(),s.size(),t.data(),t.size(),first,special);
    if(n<0) throw runtime_error("Tokenization failed.");
    t.resize(n);return t;
}
static bool muse(){
    auto t=llama_model_chat_template(model,nullptr);
    return t && strstr(t,"assistant to=self") && strstr(t,"Reasoning strength");
}
static string escapeMuse(string x){
    for(string key:{"<|","<image>","<video>"}){
        size_t pos=0;
        while((pos=x.find(key,pos))!=string::npos)x.insert(pos+1," ");
    }
    return x;
}
static Tokens frame(const string &user,bool first,int mode=0){
    const char *tpl=llama_model_chat_template(model,nullptr);
    string format=tpl?tpl:"chatml";
    string start,end;
    if(muse()){
        start="<|start|>user<|message|>";
        end="<|eot|><|start|>assistant";
        if(mode==0)end+=" to=user<|message|>";
    }else{
        llama_chat_message msg={"user","EMBER_INPUT_811"};
        vector<char> buf(65536);
        int n=llama_chat_apply_template(format.c_str(),&msg,1,true,buf.data(),buf.size());
        if(n<0 || n>=buf.size())throw runtime_error("Unsupported GGUF chat template.");
        string s(buf.data(),n);auto pos=s.find(msg.content);
        if(pos==string::npos)throw runtime_error("Missing input marker.");
        start=s.substr(0,pos); end=s.substr(pos+strlen(msg.content));
    }
    auto t=encode(start,first);
    auto append=[&](Tokens a){t.insert(t.end(),a.begin(),a.end());};
    append(encode(muse()?escapeMuse(user):user,false,false));append(encode(end,false));
    return t;
}
static llama_token terminator(){
    auto t=llama_vocab_eot(vocab);
    return t==LLAMA_TOKEN_NULL?llama_vocab_eos(vocab):t;
}
static void decode(llama_token *t,int n){
    if(llama_decode(ctx,llama_batch_get_one(t,n)))throw runtime_error("Decode failed. Start a new chat.");
    llama_synchronize(ctx);
}
#include "vision.inc"
static void generate(string user,int mode=0,NSData *image=nil){
    imagePositions=0;
    if(!ctx)throw runtime_error("Load a model first.");
    auto begin=llama_time_us();
    int prior=used();
    Tokens prompt;
    auto next=frame(user,prior==0,mode);
    size_t limit=llama_n_ctx(ctx);
    if(next.size()+3>=limit)throw runtime_error("This message exceeds the context window. Shorten it and retry.");
    if(prior && prior+next.size()+128>limit){
        llama_memory_clear(llama_get_memory(ctx),true);
        prior=0;
    }
    if(!prior){
        // Rebuild from the most recent whole turns that still fit.
        if(!image && any_of(history.begin(),history.end(),[](const auto &turn){return turn.first.rfind("📷 ",0)==0;})){
            lock_guard<mutex> l(guard);
            errorText="Context refreshed from text. Reattach the picture for visual questions.";
        }
        vector<Tokens> tail;
        size_t budget=limit-next.size()-min<size_t>(512,(limit-next.size())/2);
        for(auto it=history.rbegin();it!=history.rend();++it){
            auto f=frame(it->first,false,0);
            auto ans=encode(muse()?escapeMuse(it->second):it->second,false,false);
            f.insert(f.end(),ans.begin(),ans.end());f.push_back(terminator());
            if(f.size()>budget)break;
            budget-=f.size();tail.push_back(std::move(f));
        }
        if(tail.size()<history.size()){
            lock_guard<mutex> l(guard);errorText="Context refreshed using recent turns. Full transcript retained.";
        }
        if(!tail.empty() && llama_vocab_get_add_bos(vocab))prompt.push_back(llama_vocab_bos(vocab));
        for(auto it=tail.rbegin();it!=tail.rend();++it)prompt.insert(prompt.end(),it->begin(),it->end());
        next=frame(user,tail.empty(),mode);
    }
    prompt.insert(prompt.end(),next.begin(),next.end());
    if(prior+prompt.size()+2>limit)throw runtime_error("Message too long for this context.");
    llama_perf_context_reset(ctx);
    {lock_guard<mutex> l(guard); data_[PromptUs]=data_[ThinkingUs]=0;data_[Prior]=prior; data_[Prefill]=data_[TTFT]=data_[Rate]=data_[Generated]=data_[Stopped]=0;}
    auto preStart=llama_time_us();
    if(image){
        auto head=encode("<|start|>user<|message|>",prior==0 && prompt.size()==next.size());
        size_t offset=prompt.size()-next.size()+head.size();
        Tokens prefix(prompt.begin(),prompt.begin()+offset);
        prompt.erase(prompt.begin(),prompt.begin()+offset);
        imagePositions=evaluateImage(image,prefix,prompt);
    }
    for(size_t i=0;i<prompt.size();){
        int count=min<size_t>(512,prompt.size()-i);
        decode(prompt.data()+i,count);i+=count;
        lock_guard<mutex> l(guard);data_[Used]=used();data_[Prefill]=used()-prior;
    }
    auto preEnd=llama_time_us();
    {lock_guard<mutex> l(guard);data_[PromptUs]=preEnd-preStart;}
    auto sampler=unique_ptr<llama_sampler,decltype(&llama_sampler_free)>(llama_sampler_init_greedy(),llama_sampler_free);
    bool isMuse=muse();
    char family[128]={};
    llama_model_meta_val_str(model,"general.architecture",family,sizeof(family));
    bool qwen=string(family)=="qwen2";
    if(isMuse || qwen){
        sampler.reset(llama_sampler_chain_init(llama_sampler_chain_default_params()));
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_top_k(qwen?20:64));
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_temp(qwen?0.7f:1.0f));
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_top_p(qwen?0.8f:0.95f,1));
        llama_sampler_chain_add(sampler.get(),llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    }
    string answer,header;
    bool readingHeader=isMuse && mode!=0,visible=!readingHeader;
    bool internal=false;
    int64_t thinking=0;
    int count=0;
    while(true){
        if(isMuse && mode==1 && !visible && count>=32 && !cancelJob){
            auto bridge=encode("<|eom|><|start|>assistant to=user<|message|>",false);
            if(used()+bridge.size()+2<llama_n_ctx(ctx)){
                decode(bridge.data(),bridge.size());count+=bridge.size();
                visible=true;readingHeader=false;internal=false;
            }else cancelJob=true;
        }
        auto step=llama_time_us();
        bool inSelf=internal;
        bool stop=cancelJob || used()+1>=llama_n_ctx(ctx);
        auto token=stop?terminator():llama_sampler_sample(sampler.get(),ctx,-1);
        bool done=stop||llama_vocab_is_eog(vocab,token);
        if(!done){
            char piece[16384];int n=llama_token_to_piece(vocab,token,piece,sizeof(piece),0,isMuse);
            if(n<0)throw runtime_error("Invalid token.");
            string part(piece,n);count++;
            if(isMuse && (part=="<|eom|>" || part=="<|start|>")){
                internal=false;readingHeader=true;visible=false;header.clear();
            }else if(readingHeader){
                if(part=="<|message|>"){
                    readingHeader=false;
                    internal=header==" to=self" || header=="assistant to=self";
                    visible=header==" to=user" || header=="assistant to=user";
                }else header+=part;
            }else if(visible)answer+=part;
            lock_guard<mutex> l(guard);
            if(!data_[TTFT] && !answer.empty())data_[TTFT]=llama_time_us()-begin;
            reply=answer;
        }
        decode(&token,1);
        if(inSelf)thinking+=llama_time_us()-step;
        auto perf=llama_perf_context(ctx);
        {lock_guard<mutex> l(guard);
         data_[Used]=used();data_[Generated]=count;data_[ThinkingUs]=thinking;
         if(!done && perf.t_eval_ms>0)data_[Rate]=llround(10000.0*perf.n_eval/perf.t_eval_ms);
         data_[Stopped]=stop;}
        if(done)break;
    }
    history.emplace_back(image?"📷 "+user:user,answer);if(saveChat())saveKV();else discardCache();
}
extern "C" int64_t ember_num(int32_t k){
    if(k==23)return attachment!=nil;
    if(k==24)return imagePositions;
    if(k==25){bool changed=pasteChanged;pasteChanged=false;return changed;}
    if(k==21)return progressPct;
    if(k==17){attachDrop();return queuedURL!=nil;}
    if(k==18)return titles.size();
    if(k==19)return [NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]]==NSAppearanceNameAqua;
    if(k==20)return (int64_t)NSProcessInfo.processInfo.systemUptime;
    if(k==16)return selected;
    if(k==22){lock_guard<mutex> l(guard);return errorText.rfind("Context refreshed",0)==0;}
    if(k==12)return cacheStatus;
    if(k==11)return history.size();
    if(k==Busy)return busy;
    if(k==Count)return files.size();
    lock_guard<mutex> l(guard);return data_[k];
}
extern "C" uint64_t ember_read(int32_t k,uint8_t *out,size_t len){
    lock_guard<mutex> l(guard);
    if(k==-1000000 || k==-1000001 || k<=-2000000){
        string result=k==-1000000?report():k==-1000001?errorText:titles.at(-2000000-k);
        size_t n=min(result.size(),len);memcpy(out,result.data(),n);return n;
    }
    const string &s=k<=-4?(((-k-4)%2)?history.at((-k-4)/2).second:history.at((-k-4)/2).first):k==-1?reply:k==-2?errorText:k==-3?folder:labels.at(k);
    size_t n=min(s.size(),len);memcpy(out,s.data(),n);return n;
}
static void scan(NSURL *dir){
    files.clear();labels.clear();folder=dir.path.UTF8String;
    NSFileManager *fm=NSFileManager.defaultManager;
    NSArray *items=[fm contentsOfDirectoryAtPath:dir.path error:nil];
    for(NSString *name in [items sortedArrayUsingSelector:@selector(localizedStandardCompare:)]){
        if([name.lowercaseString containsString:@"mmproj"])continue;
        if(![name.pathExtension.lowercaseString isEqual:@"gguf"])continue;
        NSString *path=[dir.path stringByAppendingPathComponent:name];
        NSDictionary *attr=[fm attributesOfItemAtPath:path error:nil];
        if(![attr.fileType isEqual:NSFileTypeRegular])continue;
        files.emplace_back(path.UTF8String);
        NSString *size=[NSByteCountFormatter stringFromByteCount:attr.fileSize countStyle:NSByteCountFormatterCountStyleFile];
        labels.emplace_back([[NSString stringWithFormat:@"%@  ·  %@",name.stringByDeletingPathExtension,size] UTF8String]);
    }
}
extern "C" void ember_action(int32_t op,int32_t index,const uint8_t *bytes,size_t n){
    @autoreleasepool {
    string text=n?string((const char*)bytes,n):"";
    if(op==9){cancelJob=true;if(worker.joinable())worker.join();unload();return;}
    if(op==5){cancelJob=true;return;}
    if(op==6){auto pb=NSPasteboard.generalPasteboard;[pb clearContents];[pb setString:@(text.c_str()) forType:NSPasteboardTypeString];return;}
    if(busy)return;
    if(worker.joinable())worker.join();
    errorText.clear();
    if(op==0){
        NSURL *icon=[NSBundle.mainBundle URLForResource:@"Ember" withExtension:@"icns"];
        if(icon){
            NSImage *image=[[NSImage alloc] initWithContentsOfURL:icon];
            if(image)NSApplication.sharedApplication.applicationIconImage=image;
        }
        registerDrop();registerPaste();restoreChat();
        llama_backend_init();
        NSString *path=text.empty()?[NSUserDefaults.standardUserDefaults stringForKey:@"ModelsFolder"]:@(text.c_str());
        if(!path)path=[NSHomeDirectory() stringByAppendingPathComponent:@"Downloads"];
        scan([NSURL fileURLWithPath:path]);return;
    }
    if(op==16){
        if(!projector()){errorText="Place the matching Muse mmproj beside your GGUF.";return;}
        auto panel=NSOpenPanel.openPanel;
        panel.allowedFileTypes=@[@"png",@"jpg",@"jpeg",@"heic",@"webp",@"tiff"];
        panel.prompt=@"Attach";
        if([panel runModal]==NSModalResponseOK)attachURL(panel.URL);
        return;
    }
    if(op==17){attachment=nil;return;}
    if(op==2 || op==3 || op==4 || op==10 || op==12 || op==13){attachment=nil;imagePositions=0;}
    if(op==10){archiveCurrent();history.clear();resetSession();return;}
    if(op==11){listChats();return;}
    if(op==12){switchChat(index);return;}
    if(op==13 && index>=0 && index<history.size()){
        archiveCurrent();history.resize(index);resetSession();saveChat();return;
    }
    if(op==14 && index>=0 && index<archivePaths.count){
        for(NSString *ext in @[@"",@".kv",@".meta"])
            [NSFileManager.defaultManager removeItemAtPath:[archivePaths[index] stringByAppendingString:ext] error:nil];
        listChats();return;
    }
    if(op==1 || op==15){
        selected=-1;
        auto panel=NSOpenPanel.openPanel;panel.canChooseFiles=YES;panel.canChooseDirectories=YES;
        panel.message=@"Choose a chat GGUF or a folder of models. You can drag a file here from Finder.";
        panel.prompt=@"Open";
        if(op==15 || [panel runModal]==NSModalResponseOK){
            NSURL *url=op==15?queuedURL:panel.URL;queuedURL=nil;
            if(!url)return;
            bool single=!url.hasDirectoryPath;
            if(single && op==15 && ![url.path.pathExtension.lowercaseString isEqual:@"gguf"]){
                attachURL(url);return;
            }
            if(single)try{checkFile(url.path);}catch(const exception &e){errorText=e.what();return;}
            NSURL *dir=single?url.URLByDeletingLastPathComponent:url;
            if(folder!=dir.path.UTF8String || !single){attachment=nil;imagePositions=0;unload();scan(dir);}
            if(single){
                auto it=find(files.begin(),files.end(),string(url.path.UTF8String));
                if(it==files.end()){attachment=nil;imagePositions=0;unload();scan(dir);it=find(files.begin(),files.end(),string(url.path.UTF8String));}
                if(it!=files.end())selected=it-files.begin();
                else errorText="Select a regular GGUF file.";
            }else if(files.empty())errorText="No GGUF files here. Choose a folder containing chat GGUFs.";
            [NSUserDefaults.standardUserDefaults setObject:dir.path forKey:@"ModelsFolder"];
        }return;
    }
    if(op==3){unload();return;}
    if(op==4){discardCache();history.clear();data_[PromptUs]=data_[ThinkingUs]=0;saveChat();reply.clear();if(ctx)llama_memory_clear(llama_get_memory(ctx),true);
        for(int i=Prior;i<=Stopped;i++)if(i!=Capacity)data_[i]=0;return;}
    progressPct=0;cancelJob=false;busy=true;reply.clear();
    NSData *image=attachment;attachment=nil;
    worker=thread([=]{
        @autoreleasepool {
            try{if(op==2)loadModel(index);else generate(text,index,image);}
            catch(const exception &e){
                if(op!=2 && ctx)llama_memory_clear(llama_get_memory(ctx),true);
                lock_guard<mutex> l(guard);errorText=e.what();if(op!=2)data_[Used]=0;
            }
            busy=false;
        }
    });
    }
}
