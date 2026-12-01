---
title: "Test social preview metadata before Flutter boots"
tags: webdev,flutter,testing
published: false
---

## Capture the response before JavaScript runs

The title in an open Flutter Web tab can be correct while a social card still shows the home page image. The tab can update its title after launch. A crawler can make its decision from the HTML in the first response. Those observations answer different questions, so put them in separate tests.

Start with an ordinary HTTP GET of the shared route. Keep the body and inspect the actual head element. Look for the expected canonical URL, one Open Graph title, and one Open Graph image. Comparing with the home page is a useful sanity check. A route that returns 200 with the same image and title as the home page still has a metadata problem. When a legacy URL should represent the same page, check that the responses agree on the canonical URL and the card fields.

## Fetch the image and then open the app

Download the image URL in the head. Check its status, declared content type, and decoded dimensions. A successful HTML fallback can produce a 200 at an image path, so a status check alone misses an important failure. An image decoder makes that distinction explicit. If you generate multiple cards on demand, compare the bytes for two targets with different content to check that the generator is receiving the intended input.

Next, open the shared URL in a fresh browser context. Wait for a page-specific control or heading and confirm that the Flutter bootstrap script loaded. If the route changes dynamically, test the legacy URL separately and check the final path. These checks give you evidence about actual navigation in addition to the raw response.

## Keep the two results in the release record

Record the exact URL used for each check, the metadata found in the response, and the visible page in the browser. A social service can cache a previous response, so record the platform preview as a separate observation. If the card still looks old, the raw metadata and the image response give you two concrete places to start the investigation. You can also repeat the checks with the platform's documented crawler user agent to see what your server returns to that client.
