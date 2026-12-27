#include "engine.mm"
#include <cassert>
#include <iostream>
static NSData *fixture(bool circle){
    auto rep=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr pixelsWide:512 pixelsHigh:512 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:2048 bitsPerPixel:32];
    for(int y=0;y<512;y++)for(int x=0;x<512;x++){
        int a=x-256,b=y-256;
        bool inside=circle?a*a+b*b<170*170:abs(a)<165&&abs(b)<165;
        auto d=rep.bitmapData+4*(512*y+x);
        d[0]=!inside||circle?255:0;d[1]=inside?0:255;d[2]=!inside||!circle?255:0;d[3]=255;
    }
    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}
static void sendMessage(const string &q){
    ember_action(7,0,(const uint8_t*)q.data(),q.size());
    worker.join();
    if(!errorText.empty()){cerr<<errorText<<endl;exit(1);}
    assert(!attachment);
}
int main(int argc,char **argv){@autoreleasepool{
    assert(argc==2);
    llama_backend_init();
    files={argv[1]};
    loadModel(0);
    assert(projector());
    for(bool circle:{true,false}){
        ember_action(4,0,nullptr,0);
        NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".png"]];
        assert([fixture(circle) writeToFile:path atomically:YES]);
        queuedURL=[NSURL fileURLWithPath:path];
        ember_action(15,0,nullptr,0);
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        assert(ember_num(23));
        sendMessage("What color is the shape? Reply with one word.");
        int prev=used();
        cerr<<"image="<<imagePositions<<" prefill="<<data_[Prefill]<<" used="<<prev<<" answer="<<reply<<endl;
        assert(imagePositions>0 && [@(reply.c_str()) localizedCaseInsensitiveContainsString:circle?@"red":@"blue"]);
        string q="What shape was it? One word.";
        sendMessage(q);
        cerr<<"reused="<<data_[Prior]<<" prefill="<<data_[Prefill]<<" answer="<<reply<<endl;
        assert(data_[Prior]==prev && data_[Prefill]==frame(q,false).size());
        assert([@(reply.c_str()) localizedCaseInsensitiveContainsString:circle?@"circle":@"square"]);
    }
    unload();llama_backend_free();
}}
