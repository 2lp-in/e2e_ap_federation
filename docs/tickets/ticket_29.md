
  # #29 Configure WordPress IndieWeb plugins interop testbed (closed)         
                                                                              
  @lumenpink created 2026-09-21 22:11                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated, lightweight Docker Compose environment to test full    
  bidirectional IndieWeb compatibility (Webmentions, Micropub, Microsub,      
  Microformats2) against WordPress equipped with IndieWeb plugins.            
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/wordpress/docker- 
  compose.yml) running WordPress + MySQL + WP-CLI.                            
  2. Pre-install IndieWeb plugin suite: Webmention, Semantic Linkbacks,       
  IndieAuth, Micropub.                                                        
  3. Automated provisioning script to publish a test post on WordPress, send  
  Webmention to Indieinabox, and verify linkbacks and pingbacks.              
  4. Independent execution.                                                   

