# Find an earlier message

This guide describes development builds after 1.8.0. If you remember the words “north entrance” from an old answer, search for those words. The preview shows the match in the original sentence, even if the message starts with several paragraphs about another subject.

## iPhone, iPad and Mac

Open the library and type in **Search titles and messages**. From the sidebar, enter a phrase and choose **Search saved messages** or press Return. The library opens with that phrase already filled in. Titles and tags filter immediately. Matching messages appear in a separate section after a brief pause in typing. Turn on **Starred messages** to browse favorites or search within them. Use **Search earlier messages** to continue down the timeline.

Select a recent result to go to its message. A result outside the newest page first shows the matching text and up to two neighboring messages. Go back to keep searching, or choose **Open chat** for the current conversation. **Show this message in chat** loads the original position and all newer messages. In a long conversation that action can take time. The preview alone leaves your draft and current conversation untouched.

The app shows up to 60 results at a time, most recent first. Switching the filter or editing the query retires the previous results. A new incoming message cannot push a result from the previous page onto the next one. Start a fresh search to include newer messages.

The library searches saved message text, including replies. It excludes separate attachment text, private chats, unsent drafts, message receipts and saved notes. Search within an attachment from the attachment viewer. Use Memory for saved notes. A message can contain text you explicitly pasted from either source.

## Android and Windows

In the sidebar, typing filters chat titles and recent previews. Choose **Search saved messages** or press Enter to look beyond those previews. Expand a chat to see the location and text of the matching messages. Choose **Older matches** to go further back within that chat. **Open chat** goes to the normal conversation view. The [shared client guide](../platforms/shared/README.md#search-earlier-messages) lists the per-page limits and exclusions.

## Matching rules

Ordinary message search finds the first literal occurrence per message. It folds ASCII letter case. Chinese and Japanese characters, spaces and punctuation match as written. Shorten the phrase if the wording or spacing has changed. Apple devices accept up to 1,024 UTF-8 bytes and keep the system's locale-aware matching for starred messages. Android and Windows accept up to 256 UTF-8 bytes.

This search runs on the device without a model, external service or additional search index. It cannot change a message, send a draft, enable memory or add an earlier chat to a model request.

## Implementation checks

The [common matcher](../core/include/vey_history_match.hpp) works on UTF-8 byte offsets. Each client chooses how much surrounding text to show. The [Apple store](../core/src/Store.cpp) returns short excerpts in batches and can supply just the body of a starred message for local language matching. Pagination uses the last visited order and message ID. See [SQLite row values](https://www.sqlite.org/rowvalue.html#scrolling_window_queries) and the [column lifetime rules](https://www.sqlite.org/c3ref/column_blob.html).

Run the [store checks](../tests/store_test.cpp) and [Apple navigation checks](../tests/apple-navigation/Checks.swift) to verify late matches, deletion, ties, local cancellation and draft handling. The [Android and Windows native reader](../platforms/shared/native/saved-messages.h) processes one saved record at a time. Its [interface tests](../platforms/shared/tests/saved-search.cjs) cover stale replies, changing pages, keeping the draft and showing exact Unicode excerpts.
