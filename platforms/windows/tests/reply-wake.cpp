// SPDX-License-Identifier: MIT
// Pure queue checks. No window, browser or OS calls.
#include "../src/reply-wake.h"
#include <atomic>
#include <cassert>
#include <iostream>
#include <thread>
using vey::windows::ReplyWake;
int main(){
    ReplyWake queue;
    std::atomic<unsigned> posts{0};
    auto post=[&]{++posts;return true;};
    assert(!queue.request("failed",1,[]{return false;}));
    assert(queue.take().empty());
    for(int i=0;i<20;i++)assert(queue.request(std::to_string(i),i+1,post));
    assert(!queue.request("overflow",21,post));
    assert(queue.request("0",70,post));
    assert(queue.request("0",1,post));
    auto batch=queue.take();
    assert(posts==1&&batch.size()==20&&batch.at("0")==70);
    // Model a late re-arm racing a newer ticket for the same request.
    auto request=[&](unsigned start){
        for(unsigned i=0;i<5000;i++)assert(queue.request("reply",start+2*i,post));
    };
    std::thread producer(request,101);
    request(100);
    producer.join();
    batch=queue.take();
    assert(posts==2&&batch.size()==1&&batch.at("reply")==10099);
    assert(queue.take().empty());
    assert(queue.request("reply",10100,post));
    queue.close();
    assert(queue.take().empty()&&!queue.request("reply",10101,post)&&posts==3);
    std::cout<<"Deferred Windows replies stay bounded, ordered and closed after teardown.\n";
}
