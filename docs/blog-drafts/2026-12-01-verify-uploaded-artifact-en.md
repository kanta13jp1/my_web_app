---
title: "Verify the artifact users download, not the one your build just produced"
tags: testing,webdev,devops
published: false
---

## Start with a small, named expectation

A local test may verify the exact file created by your build. After deployment, users load the file from a public address. That extra step introduces routing, compression, and cache decisions. I like to write down one expectation before checking the deployment: the public address returns the media type I intended, and a decoder can read the content.

Take a PNG download as an example. Fetch the public address and keep the response and headers together. A web app's fallback route can return a successful HTML page for a missing path. If you only assert that the status is 200, the download can fail for users and still pass CI. Check the content type and decode the image. Dimensions are a useful additional assertion because resizing or fallback images can create a valid PNG that fails the design requirement.

## Compare against a stable reference

Choose how to establish identity. When a published artifact should be byte-identical to the validated build output, compare a cryptographic digest of the two files. If the service transforms the file legitimately, check stable properties instead. For example, decode dimensions, verify that the expected page metadata points at the image, and compare the content visually when the image is part of the user experience.

Write down whether your test ran against a preview URL, a revision URL, or the live address. If the deployment platform permits multiple versions at once, check the live URL again after release. A good preview proves that the revision can serve the file. It cannot establish which revision the public route uses.

## Make failures easy to locate

Keep the response body long enough to diagnose a failed assertion. A type mismatch points to the serving route. A valid but mismatched file points to a different version or cached asset. An image that matches all binary checks but looks wrong needs a rendering check. Start by adding this sequence to just one important download so that the result is easy to maintain.
